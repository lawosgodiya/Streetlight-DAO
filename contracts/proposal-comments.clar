;; Proposal Comments System for Streetlight DAO
;; Enables community discussion on proposals before voting

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u201))
(define-constant ERR_COMMENT_NOT_FOUND (err u202))
(define-constant ERR_INVALID_CONTENT (err u203))
(define-constant ERR_COMMENT_TOO_LONG (err u204))
(define-constant ERR_NO_VOTING_POWER (err u205))

;; Data variables
(define-data-var comment-counter uint u0)
(define-data-var max-comment-length uint u300)

;; Comment storage - maps comment ID to comment details
(define-map comments
  uint
  {
    id: uint,
    proposal-id: uint,
    author: principal,
    content: (string-ascii 300),
    parent-comment-id: (optional uint),
    created-block: uint,
    author-reputation: uint,
    is-reply: bool
  }
)

;; Proposal comment counts - tracks number of comments per proposal
(define-map proposal-comment-counts
  uint
  uint
)

;; Member comment history - tracks comments by author
(define-map member-comments
  principal
  {
    total-comments: uint,
    last-comment-block: uint,
    first-comment-block: uint
  }
)

;; Comment likes - allows members to like comments
(define-map comment-likes
  { comment-id: uint, liker: principal }
  bool
)

;; Comment like counts
(define-map comment-like-counts
  uint
  uint
)

;; Public function to add a comment to a proposal
(define-public (add-comment (proposal-id uint) (content (string-ascii 300)))
  (let
    (
      (comment-id (+ (var-get comment-counter) u1))
      (current-block stacks-block-height)
      (voter-power (contract-call? .Streetlight get-member-voting-power tx-sender))
      (author-reputation (get-member-reputation-score tx-sender))
      (current-count (default-to u0 (map-get? proposal-comment-counts proposal-id)))
      (member-history (default-to 
        { total-comments: u0, last-comment-block: u0, first-comment-block: u0 }
        (map-get? member-comments tx-sender)))
    )
    ;; Verify member has voting power
    (asserts! (> voter-power u0) ERR_NO_VOTING_POWER)
    ;; Verify proposal exists
    (asserts! (is-some (contract-call? .Streetlight get-proposal proposal-id)) ERR_PROPOSAL_NOT_FOUND)
    ;; Verify content is not empty
    (asserts! (> (len content) u0) ERR_INVALID_CONTENT)
    
    ;; Store the comment
    (map-set comments comment-id
      {
        id: comment-id,
        proposal-id: proposal-id,
        author: tx-sender,
        content: content,
        parent-comment-id: none,
        created-block: current-block,
        author-reputation: author-reputation,
        is-reply: false
      }
    )
    
    ;; Update proposal comment count
    (map-set proposal-comment-counts proposal-id (+ current-count u1))
    
    ;; Update member comment history
    (map-set member-comments tx-sender
      {
        total-comments: (+ (get total-comments member-history) u1),
        last-comment-block: current-block,
        first-comment-block: (if (is-eq (get total-comments member-history) u0) 
          current-block 
          (get first-comment-block member-history))
      }
    )
    
    ;; Increment comment counter
    (var-set comment-counter comment-id)
    (ok comment-id)
  )
)

;; Public function to reply to an existing comment
(define-public (reply-to-comment (parent-comment-id uint) (content (string-ascii 300)))
  (let
    (
      (parent-comment (unwrap! (map-get? comments parent-comment-id) ERR_COMMENT_NOT_FOUND))
      (proposal-id (get proposal-id parent-comment))
      (comment-id (+ (var-get comment-counter) u1))
      (current-block stacks-block-height)
      (voter-power (contract-call? .Streetlight get-member-voting-power tx-sender))
      (author-reputation (get-member-reputation-score tx-sender))
      (current-count (default-to u0 (map-get? proposal-comment-counts proposal-id)))
      (member-history (default-to 
        { total-comments: u0, last-comment-block: u0, first-comment-block: u0 }
        (map-get? member-comments tx-sender)))
    )
    ;; Verify member has voting power
    (asserts! (> voter-power u0) ERR_NO_VOTING_POWER)
    ;; Verify content is not empty
    (asserts! (> (len content) u0) ERR_INVALID_CONTENT)
    
    ;; Store the reply
    (map-set comments comment-id
      {
        id: comment-id,
        proposal-id: proposal-id,
        author: tx-sender,
        content: content,
        parent-comment-id: (some parent-comment-id),
        created-block: current-block,
        author-reputation: author-reputation,
        is-reply: true
      }
    )
    
    ;; Update proposal comment count
    (map-set proposal-comment-counts proposal-id (+ current-count u1))
    
    ;; Update member comment history
    (map-set member-comments tx-sender
      {
        total-comments: (+ (get total-comments member-history) u1),
        last-comment-block: current-block,
        first-comment-block: (if (is-eq (get total-comments member-history) u0) 
          current-block 
          (get first-comment-block member-history))
      }
    )
    
    ;; Increment comment counter
    (var-set comment-counter comment-id)
    (ok comment-id)
  )
)

;; Public function to like a comment
(define-public (like-comment (comment-id uint))
  (let
    (
      (comment (unwrap! (map-get? comments comment-id) ERR_COMMENT_NOT_FOUND))
      (voter-power (contract-call? .Streetlight get-member-voting-power tx-sender))
      (current-likes (default-to u0 (map-get? comment-like-counts comment-id)))
    )
    ;; Verify member has voting power
    (asserts! (> voter-power u0) ERR_NO_VOTING_POWER)
    
    ;; Add like
    (map-set comment-likes { comment-id: comment-id, liker: tx-sender } true)
    (map-set comment-like-counts comment-id (+ current-likes u1))
    (ok true)
  )
)

;; Private function to get member reputation score
(define-private (get-member-reputation-score (member principal))
  (let
    (
      (reputation-data (contract-call? .Streetlight get-member-reputation member))
    )
    (if (is-some reputation-data)
      (get reputation-score (unwrap-panic reputation-data))
      u0)
  )
)

;; Read-only function to get a specific comment
(define-read-only (get-comment (comment-id uint))
  (map-get? comments comment-id)
)

;; Read-only function to get comments for a proposal
(define-read-only (get-proposal-comments (proposal-id uint))
  (ok {
    proposal-id: proposal-id,
    comment-count: (default-to u0 (map-get? proposal-comment-counts proposal-id))
  })
)

;; Read-only function to get member's comment history
(define-read-only (get-member-comment-history (member principal))
  (map-get? member-comments member)
)

;; Read-only function to get comment like count
(define-read-only (get-comment-likes (comment-id uint))
  (default-to u0 (map-get? comment-like-counts comment-id))
)

;; Read-only function to check if member liked a comment
(define-read-only (get-member-comment-like (comment-id uint) (member principal))
  (default-to false (map-get? comment-likes { comment-id: comment-id, liker: member }))
)

;; Read-only function to get total comment count
(define-read-only (get-total-comment-count)
  (var-get comment-counter)
)

;; Read-only function to get system settings
(define-read-only (get-comment-system-info)
  (ok {
    total-comments: (var-get comment-counter),
    max-comment-length: (var-get max-comment-length)
  })
)
