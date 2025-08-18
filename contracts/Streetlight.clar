(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u101))
(define-constant ERR_PROPOSAL_EXPIRED (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_INSUFFICIENT_FUNDS (err u104))
(define-constant ERR_PROPOSAL_NOT_PASSED (err u105))
(define-constant ERR_PROPOSAL_ALREADY_EXECUTED (err u106))
(define-constant ERR_INVALID_AMOUNT (err u107))
(define-constant ERR_INVALID_DURATION (err u108))
(define-constant ERR_INSUFFICIENT_REPUTATION (err u109))
(define-constant ERR_INVALID_REPUTATION_ACTION (err u110))
(define-constant ERR_REPUTATION_COOLDOWN (err u111))
(define-constant ERR_CANNOT_DELEGATE_TO_SELF (err u112))
(define-constant ERR_DELEGATE_NOT_FOUND (err u113))
(define-constant ERR_DELEGATION_CIRCULAR (err u114))
(define-constant ERR_DELEGATION_LIMIT_EXCEEDED (err u115))
(define-constant ERR_DELEGATE_INSUFFICIENT_REPUTATION (err u116))

(define-data-var proposal-counter uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var minimum-vote-threshold uint u5)
(define-data-var voting-duration uint u1008)
(define-data-var reputation-multiplier-enabled bool true)
(define-data-var max-reputation-multiplier uint u300)
(define-data-var max-delegations-per-delegate uint u100)
(define-data-var delegation-enabled bool true)
(define-data-var minimum-delegate-reputation uint u1000)

(define-map proposals
  uint
  {
    id: uint,
    proposer: principal,
    title: (string-ascii 50),
    description: (string-ascii 200),
    location: (string-ascii 100),
    amount: uint,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    passed: bool
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, amount: uint }
)

(define-map member-voting-power
  principal
  uint
)

(define-map member-reputation
  principal
  {
    reputation-score: uint,
    total-votes-cast: uint,
    successful-votes: uint,
    proposals-created: uint,
    join-block: uint,
    last-activity-block: uint,
    reputation-level: uint,
    streak-count: uint,
    last-reputation-update: uint
  }
)

(define-map reputation-actions
  { member: principal, action-type: (string-ascii 20), block-height: uint }
  { reputation-gained: uint, multiplier-applied: uint }
)

(define-map reputation-levels
  uint
  {
    level-name: (string-ascii 20),
    min-reputation: uint,
    voting-multiplier: uint,
    proposal-threshold: uint,
    special-privileges: bool
  }
)

(define-map delegations
  principal
  {
    delegate: principal,
    amount: uint,
    delegation-block: uint,
    active: bool
  }
)

(define-map delegate-info
  principal
  {
    total-delegated-power: uint,
    delegation-count: uint,
    is-delegate: bool,
    delegate-since-block: uint
  }
)

(define-map delegate-votes
  { proposal-id: uint, delegate: principal }
  { 
    vote: bool, 
    delegated-power-used: uint,
    vote-block: uint
  }
)

(define-public (join-dao (stake-amount uint))
  (begin
    (asserts! (> stake-amount u0) ERR_INVALID_AMOUNT)
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) stake-amount))
    (map-set member-voting-power tx-sender 
      (+ (default-to u0 (map-get? member-voting-power tx-sender)) stake-amount))
    (unwrap-panic (initialize-member-reputation tx-sender))
    (ok true)
  )
)

(define-public (submit-proposal 
  (title (string-ascii 50))
  (description (string-ascii 200))
  (location (string-ascii 100))
  (amount uint)
)
  (let 
    (
      (proposal-id (+ (var-get proposal-counter) u1))
      (current-block stacks-block-height)
      (end-block (+ current-block (var-get voting-duration)))
      (voting-power (default-to u0 (map-get? member-voting-power tx-sender)))
    )
    (asserts! (> voting-power u0) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount (var-get treasury-balance)) ERR_INSUFFICIENT_FUNDS)
    
    (map-set proposals proposal-id
      {
        id: proposal-id,
        proposer: tx-sender,
        title: title,
        description: description,
        location: location,
        amount: amount,
        votes-for: u0,
        votes-against: u0,
        start-block: current-block,
        end-block: end-block,
        executed: false,
        passed: false
      }
    )
    (var-set proposal-counter proposal-id)
    (unwrap-panic (update-member-reputation tx-sender "proposal-created" u15))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (support bool))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-block stacks-block-height)
      (base-voter-power (default-to u0 (map-get? member-voting-power tx-sender)))
      (reputation-multiplier (get-reputation-voting-multiplier tx-sender))
      (final-voter-power (if (var-get reputation-multiplier-enabled)
        (/ (* base-voter-power reputation-multiplier) u100)
        base-voter-power))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (> base-voter-power u0) ERR_UNAUTHORIZED)
    (asserts! (<= current-block (get end-block proposal)) ERR_PROPOSAL_EXPIRED)
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    
    (map-set votes { proposal-id: proposal-id, voter: tx-sender }
      { vote: support, amount: final-voter-power })
    
    (let 
      (
        (updated-proposal 
          (if support
            (merge proposal { votes-for: (+ (get votes-for proposal) final-voter-power) })
            (merge proposal { votes-against: (+ (get votes-against proposal) final-voter-power) })
          )
        )
      )
      (map-set proposals proposal-id updated-proposal)
      (unwrap-panic (update-member-reputation tx-sender "vote-cast" u5))
      (ok true)
    )
  )
)

(define-public (execute-proposal (proposal-id uint))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-block stacks-block-height)
      (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
      (passed (and 
        (>= total-votes (var-get minimum-vote-threshold))
        (> (get votes-for proposal) (get votes-against proposal))
      ))
    )
    (asserts! (> current-block (get end-block proposal)) ERR_PROPOSAL_EXPIRED)
    (asserts! (not (get executed proposal)) ERR_PROPOSAL_ALREADY_EXECUTED)
    (asserts! passed ERR_PROPOSAL_NOT_PASSED)
    
    (if passed
      (begin
        (try! (as-contract (stx-transfer? (get amount proposal) tx-sender (get proposer proposal))))
        (var-set treasury-balance (- (var-get treasury-balance) (get amount proposal)))
        (map-set proposals proposal-id (merge proposal { executed: true, passed: true }))
        (unwrap-panic (update-successful-votes-for-proposal proposal-id))
        (ok true)
      )
      (begin
        (map-set proposals proposal-id (merge proposal { executed: true, passed: false }))
        (ok false)
      )
    )
  )
)

(define-public (withdraw-stake (amount uint))
  (let 
    (
      (current-power (default-to u0 (map-get? member-voting-power tx-sender)))
    )
    (asserts! (> current-power u0) ERR_UNAUTHORIZED)
    (asserts! (>= current-power amount) ERR_INSUFFICIENT_FUNDS)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (var-set treasury-balance (- (var-get treasury-balance) amount))
    (map-set member-voting-power tx-sender (- current-power amount))
    (ok true)
  )
)

(define-public (emergency-withdraw)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (let ((balance (var-get treasury-balance)))
      (try! (as-contract (stx-transfer? balance tx-sender CONTRACT_OWNER)))
      (var-set treasury-balance u0)
      (ok balance)
    )
  )
)

(define-public (update-voting-duration (new-duration uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> new-duration u0) ERR_INVALID_DURATION)
    (var-set voting-duration new-duration)
    (ok true)
  )
)

(define-public (update-vote-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> new-threshold u0) ERR_INVALID_AMOUNT)
    (var-set minimum-vote-threshold new-threshold)
    (ok true)
  )
)

(define-private (initialize-member-reputation (member principal))
  (let 
    (
      (existing-reputation (map-get? member-reputation member))
      (current-block stacks-block-height)
    )
    (if (is-none existing-reputation)
      (begin
        (map-set member-reputation member
          {
            reputation-score: u100,
            total-votes-cast: u0,
            successful-votes: u0,
            proposals-created: u0,
            join-block: current-block,
            last-activity-block: current-block,
            reputation-level: u1,
            streak-count: u0,
            last-reputation-update: current-block
          }
        )
        (unwrap-panic (initialize-reputation-levels))
        (ok true)
      )
      (ok true)
    )
  )
)

(define-private (initialize-reputation-levels)
  (begin
    (map-set reputation-levels u1
      {
        level-name: "Newcomer",
        min-reputation: u0,
        voting-multiplier: u100,
        proposal-threshold: u0,
        special-privileges: false
      }
    )
    (map-set reputation-levels u2
      {
        level-name: "Active Member",
        min-reputation: u500,
        voting-multiplier: u120,
        proposal-threshold: u3,
        special-privileges: false
      }
    )
    (map-set reputation-levels u3
      {
        level-name: "Trusted Voter",
        min-reputation: u1500,
        voting-multiplier: u150,
        proposal-threshold: u10,
        special-privileges: true
      }
    )
    (map-set reputation-levels u4
      {
        level-name: "DAO Champion",
        min-reputation: u3000,
        voting-multiplier: u200,
        proposal-threshold: u25,
        special-privileges: true
      }
    )
    (map-set reputation-levels u5
      {
        level-name: "Governance Master",
        min-reputation: u6000,
        voting-multiplier: u300,
        proposal-threshold: u50,
        special-privileges: true
      }
    )
    (ok true)
  )
)

(define-private (update-member-reputation (member principal) (action-type (string-ascii 20)) (base-points uint))
  (let 
    (
      (current-reputation (default-to 
        {
          reputation-score: u100,
          total-votes-cast: u0,
          successful-votes: u0,
          proposals-created: u0,
          join-block: stacks-block-height,
          last-activity-block: stacks-block-height,
          reputation-level: u1,
          streak-count: u0,
          last-reputation-update: stacks-block-height
        }
        (map-get? member-reputation member)
      ))
      (current-block stacks-block-height)
      (blocks-since-last-activity (- current-block (get last-activity-block current-reputation)))
      (activity-multiplier (if (<= blocks-since-last-activity u144) u150 u100))
      (streak-bonus (if (and (<= blocks-since-last-activity u144) (> (get streak-count current-reputation) u0)) u20 u0))
      (final-points (+ base-points (/ (* base-points (+ activity-multiplier streak-bonus)) u100)))
      (new-reputation-score (+ (get reputation-score current-reputation) final-points))
      (new-level (calculate-reputation-level new-reputation-score))
      (new-streak (if (<= blocks-since-last-activity u144) 
        (+ (get streak-count current-reputation) u1) 
        u0))
      (updated-reputation (merge current-reputation
        {
          reputation-score: new-reputation-score,
          total-votes-cast: (if (is-eq action-type "vote-cast") 
            (+ (get total-votes-cast current-reputation) u1) 
            (get total-votes-cast current-reputation)),
          proposals-created: (if (is-eq action-type "proposal-created") 
            (+ (get proposals-created current-reputation) u1) 
            (get proposals-created current-reputation)),
          last-activity-block: current-block,
          reputation-level: new-level,
          streak-count: new-streak,
          last-reputation-update: current-block
        }
      ))
    )
    (map-set member-reputation member updated-reputation)
    (map-set reputation-actions { member: member, action-type: action-type, block-height: current-block }
      { reputation-gained: final-points, multiplier-applied: activity-multiplier })
    (ok true)
  )
)

(define-private (update-successful-votes-for-proposal (proposal-id uint))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (proposal-passed (get passed proposal))
    )
    (if proposal-passed
      (begin
        (unwrap-panic (update-successful-votes-for-supporters proposal-id))
        (ok true)
      )
      (ok true)
    )
  )
)

(define-private (update-successful-votes-for-supporters (proposal-id uint))
  (ok true)
)

(define-private (check-delegation-circular (delegator principal) (delegate principal))
  (let
    (
      (delegate-delegation (map-get? delegations delegate))
    )
    (if (is-some delegate-delegation)
      (let
        (
          (delegate-to (get delegate (unwrap-panic delegate-delegation)))
        )
        (if (is-eq delegate-to delegator)
          ERR_DELEGATION_CIRCULAR
          (ok true)
        )
      )
      (ok true)
    )
  )
)

(define-private (calculate-reputation-level (reputation-score uint))
  (if (>= reputation-score u6000) u5
    (if (>= reputation-score u3000) u4
      (if (>= reputation-score u1500) u3
        (if (>= reputation-score u500) u2
          u1
        )
      )
    )
  )
)

(define-public (claim-reputation-bonus)
  (let 
    (
      (current-reputation (unwrap! (map-get? member-reputation tx-sender) ERR_UNAUTHORIZED))
      (current-block stacks-block-height)
      (blocks-since-last-update (- current-block (get last-reputation-update current-reputation)))
      (daily-bonus (if (>= blocks-since-last-update u144) u10 u0))
      (level-bonus (if (>= (get reputation-level current-reputation) u3) u5 u0))
      (total-bonus (+ daily-bonus level-bonus))
    )
    (asserts! (> total-bonus u0) ERR_INVALID_REPUTATION_ACTION)
    (asserts! (>= blocks-since-last-update u144) ERR_REPUTATION_COOLDOWN)
    (unwrap-panic (update-member-reputation tx-sender "daily-bonus" total-bonus))
    (ok total-bonus)
  )
)

(define-public (toggle-reputation-multiplier)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set reputation-multiplier-enabled (not (var-get reputation-multiplier-enabled)))
    (ok (var-get reputation-multiplier-enabled))
  )
)

(define-public (update-max-reputation-multiplier (new-max uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (and (>= new-max u100) (<= new-max u500)) ERR_INVALID_AMOUNT)
    (var-set max-reputation-multiplier new-max)
    (ok true)
  )
)

(define-public (delegate-voting-power (delegate principal) (amount uint))
  (let
    (
      (delegator-power (default-to u0 (map-get? member-voting-power tx-sender)))
      (delegator-reputation (map-get? member-reputation tx-sender))
      (delegate-reputation (map-get? member-reputation delegate))
      (existing-delegation (map-get? delegations tx-sender))
      (delegate-data (default-to 
        { total-delegated-power: u0, delegation-count: u0, is-delegate: false, delegate-since-block: u0 }
        (map-get? delegate-info delegate)))
      (current-block stacks-block-height)
    )
    (asserts! (var-get delegation-enabled) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender delegate)) ERR_CANNOT_DELEGATE_TO_SELF)
    (asserts! (> delegator-power u0) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= amount delegator-power) ERR_INSUFFICIENT_FUNDS)
    (asserts! (is-some delegate-reputation) ERR_DELEGATE_NOT_FOUND)
    (asserts! (>= (get reputation-score (unwrap-panic delegate-reputation)) (var-get minimum-delegate-reputation)) ERR_DELEGATE_INSUFFICIENT_REPUTATION)
    (asserts! (< (get delegation-count delegate-data) (var-get max-delegations-per-delegate)) ERR_DELEGATION_LIMIT_EXCEEDED)
    (asserts! (is-none existing-delegation) ERR_ALREADY_VOTED)
    (try! (check-delegation-circular tx-sender delegate))
    
    (map-set delegations tx-sender
      {
        delegate: delegate,
        amount: amount,
        delegation-block: current-block,
        active: true
      }
    )
    
    (map-set delegate-info delegate
      {
        total-delegated-power: (+ (get total-delegated-power delegate-data) amount),
        delegation-count: (+ (get delegation-count delegate-data) u1),
        is-delegate: true,
        delegate-since-block: (if (get is-delegate delegate-data) 
          (get delegate-since-block delegate-data) 
          current-block)
      }
    )
    
    (unwrap-panic (update-member-reputation tx-sender "delegation-created" u3))
    (unwrap-panic (update-member-reputation delegate "delegation-received" u5))
    (ok true)
  )
)

(define-public (revoke-delegation)
  (let
    (
      (delegation-data (unwrap! (map-get? delegations tx-sender) ERR_DELEGATE_NOT_FOUND))
      (delegate (get delegate delegation-data))
      (amount (get amount delegation-data))
      (delegate-data (unwrap! (map-get? delegate-info delegate) ERR_DELEGATE_NOT_FOUND))
    )
    (asserts! (get active delegation-data) ERR_DELEGATE_NOT_FOUND)
    
    (map-set delegations tx-sender (merge delegation-data { active: false }))
    
    (map-set delegate-info delegate
      {
        total-delegated-power: (- (get total-delegated-power delegate-data) amount),
        delegation-count: (- (get delegation-count delegate-data) u1),
        is-delegate: (> (get delegation-count delegate-data) u1),
        delegate-since-block: (get delegate-since-block delegate-data)
      }
    )
    
    (unwrap-panic (update-member-reputation tx-sender "delegation-revoked" u2))
    (ok true)
  )
)

(define-public (vote-as-delegate (proposal-id uint) (support bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-block stacks-block-height)
      (delegate-data (unwrap! (map-get? delegate-info tx-sender) ERR_UNAUTHORIZED))
      (delegated-power (get total-delegated-power delegate-data))
      (own-power (default-to u0 (map-get? member-voting-power tx-sender)))
      (reputation-multiplier (get-reputation-voting-multiplier tx-sender))
      (total-voting-power (+ own-power (if (var-get reputation-multiplier-enabled)
        (/ (* delegated-power reputation-multiplier) u100)
        delegated-power)))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
      (existing-delegate-vote (map-get? delegate-votes { proposal-id: proposal-id, delegate: tx-sender }))
    )
    (asserts! (get is-delegate delegate-data) ERR_UNAUTHORIZED)
    (asserts! (> delegated-power u0) ERR_UNAUTHORIZED)
    (asserts! (<= current-block (get end-block proposal)) ERR_PROPOSAL_EXPIRED)
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    (asserts! (is-none existing-delegate-vote) ERR_ALREADY_VOTED)
    
    (map-set delegate-votes { proposal-id: proposal-id, delegate: tx-sender }
      {
        vote: support,
        delegated-power-used: delegated-power,
        vote-block: current-block
      }
    )
    
    (let
      (
        (updated-proposal 
          (if support
            (merge proposal { votes-for: (+ (get votes-for proposal) total-voting-power) })
            (merge proposal { votes-against: (+ (get votes-against proposal) total-voting-power) })
          )
        )
      )
      (map-set proposals proposal-id updated-proposal)
      (unwrap-panic (update-member-reputation tx-sender "delegate-vote-cast" u8))
      (ok true)
    )
  )
)

(define-public (toggle-delegation-system)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set delegation-enabled (not (var-get delegation-enabled)))
    (ok (var-get delegation-enabled))
  )
)

(define-public (update-delegation-limits (max-delegations uint) (min-reputation uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (> max-delegations u0) ERR_INVALID_AMOUNT)
    (asserts! (> min-reputation u0) ERR_INVALID_AMOUNT)
    (var-set max-delegations-per-delegate max-delegations)
    (var-set minimum-delegate-reputation min-reputation)
    (ok true)
  )
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-member-voting-power (member principal))
  (default-to u0 (map-get? member-voting-power member))
)

(define-read-only (get-treasury-balance)
  (var-get treasury-balance)
)

(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

(define-read-only (get-voting-duration)
  (var-get voting-duration)
)

(define-read-only (get-vote-threshold)
  (var-get minimum-vote-threshold)
)

(define-read-only (get-proposal-status (proposal-id uint))
  (let 
    (
      (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
      (current-block stacks-block-height)
    )
    (ok {
      active: (<= current-block (get end-block proposal)),
      passed: (and 
        (>= (+ (get votes-for proposal) (get votes-against proposal)) (var-get minimum-vote-threshold))
        (> (get votes-for proposal) (get votes-against proposal))
      ),
      executed: (get executed proposal),
      blocks-remaining: (if (<= current-block (get end-block proposal))
        (- (get end-block proposal) current-block)
        u0
      )
    })
  )
)

(define-read-only (get-dao-stats)
  (ok {
    total-proposals: (var-get proposal-counter),
    treasury-balance: (var-get treasury-balance),
    voting-duration: (var-get voting-duration),
    vote-threshold: (var-get minimum-vote-threshold)
  })
)

(define-read-only (get-member-reputation (member principal))
  (map-get? member-reputation member)
)

(define-read-only (get-reputation-level (level-id uint))
  (map-get? reputation-levels level-id)
)

(define-read-only (get-reputation-action (member principal) (action-type (string-ascii 20)) (block-num uint))
  (map-get? reputation-actions { member: member, action-type: action-type, block-height: block-num })
)

(define-read-only (get-reputation-voting-multiplier (member principal))
  (let 
    (
      (reputation-data (map-get? member-reputation member))
      (reputation-level (if (is-some reputation-data) 
        (get reputation-level (unwrap-panic reputation-data)) 
        u1))
      (level-data (map-get? reputation-levels reputation-level))
      (base-multiplier (if (is-some level-data) 
        (get voting-multiplier (unwrap-panic level-data)) 
        u100))
      (max-multiplier (var-get max-reputation-multiplier))
    )
    (if (<= base-multiplier max-multiplier) 
      base-multiplier 
      max-multiplier)
  )
)

(define-read-only (get-member-reputation-stats (member principal))
  (let 
    (
      (reputation-data (map-get? member-reputation member))
      (current-block stacks-block-height)
    )
    (if (is-some reputation-data)
      (let 
        (
          (reputation (unwrap-panic reputation-data))
          (level-data (map-get? reputation-levels (get reputation-level reputation)))
          (voting-multiplier (get-reputation-voting-multiplier member))
          (blocks-since-join (- current-block (get join-block reputation)))
          (blocks-since-activity (- current-block (get last-activity-block reputation)))
          (participation-rate (if (> (get total-votes-cast reputation) u0)
            (/ (* (get successful-votes reputation) u100) (get total-votes-cast reputation))
            u0))
        )
        (ok {
          reputation-score: (get reputation-score reputation),
          reputation-level: (get reputation-level reputation),
          level-name: (if (is-some level-data) 
            (get level-name (unwrap-panic level-data)) 
            "Unknown"),
          voting-multiplier: voting-multiplier,
          total-votes-cast: (get total-votes-cast reputation),
          successful-votes: (get successful-votes reputation),
          proposals-created: (get proposals-created reputation),
          participation-rate: participation-rate,
          streak-count: (get streak-count reputation),
          blocks-since-join: blocks-since-join,
          blocks-since-activity: blocks-since-activity,
          has-special-privileges: (if (is-some level-data) 
            (get special-privileges (unwrap-panic level-data)) 
            false)
        })
      )
      (ok {
        reputation-score: u0,
        reputation-level: u0,
        level-name: "Not a member",
        voting-multiplier: u100,
        total-votes-cast: u0,
        successful-votes: u0,
        proposals-created: u0,
        participation-rate: u0,
        streak-count: u0,
        blocks-since-join: u0,
        blocks-since-activity: u0,
        has-special-privileges: false
      })
    )
  )
)

(define-read-only (get-reputation-system-status)
  (ok {
    multiplier-enabled: (var-get reputation-multiplier-enabled),
    max-multiplier: (var-get max-reputation-multiplier),
    total-levels: u5
  })
)

(define-read-only (get-delegation (delegator principal))
  (map-get? delegations delegator)
)

(define-read-only (get-delegate-info (delegate principal))
  (map-get? delegate-info delegate)
)

(define-read-only (get-delegate-vote (proposal-id uint) (delegate principal))
  (map-get? delegate-votes { proposal-id: proposal-id, delegate: delegate })
)

(define-read-only (get-delegation-system-status)
  (ok {
    delegation-enabled: (var-get delegation-enabled),
    max-delegations-per-delegate: (var-get max-delegations-per-delegate),
    minimum-delegate-reputation: (var-get minimum-delegate-reputation)
  })
)

(define-read-only (get-effective-voting-power (member principal))
  (let
    (
      (own-power (default-to u0 (map-get? member-voting-power member)))
      (delegate-data (map-get? delegate-info member))
      (delegated-power (if (is-some delegate-data) 
        (get total-delegated-power (unwrap-panic delegate-data)) 
        u0))
      (reputation-multiplier (get-reputation-voting-multiplier member))
    )
    (ok {
      own-voting-power: own-power,
      delegated-power: delegated-power,
      reputation-multiplier: reputation-multiplier,
      total-effective-power: (+ own-power (if (var-get reputation-multiplier-enabled)
        (/ (* delegated-power reputation-multiplier) u100)
        delegated-power))
    })
  )
)




