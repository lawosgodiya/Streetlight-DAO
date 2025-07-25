# 💡 Lightdao - Streetlight DAO

## 🌟 Overview

Lightdao is a decentralized autonomous organization (DAO) built on Stacks that enables communities to collectively fund and manage streetlight repairs and installations. Community members can stake STX tokens to gain voting power, propose streetlight projects, and vote on funding allocations.

## ✨ Features

- 🗳️ **Democratic Governance**: Community members vote on streetlight repair proposals
- 💰 **Collective Funding**: Pool resources to fund streetlight infrastructure
- 🏗️ **Proposal System**: Submit detailed proposals for streetlight projects
- ⚡ **Voting Power**: Stake STX tokens to gain voting influence
- 🔒 **Secure Treasury**: Community-controlled funding with emergency safeguards
- 📊 **Transparent Tracking**: All proposals and votes are recorded on-chain

## 🚀 Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- [Stacks CLI](https://github.com/blockstack/stacks-blockchain) (optional)

### Installation

1. Clone the repository
2. Navigate to the project directory
3. Run `clarinet check` to verify the contract

## 🔧 Usage

### Joining the DAO

To participate in the DAO, you need to stake STX tokens:

```clarity
(contract-call? .Lightdao join-dao u1000000) ;; Stake 1 STX
```

### Submitting a Proposal

Create a proposal for streetlight repair/installation:

```clarity
(contract-call? .Lightdao submit-proposal 
  "Repair Broken Streetlight"
  "The streetlight at Main St and 5th Ave has been broken for 2 weeks, affecting pedestrian safety during night hours."
  "Main St and 5th Ave intersection"
  u500000) ;; 0.5 STX funding request
```

### Voting on Proposals

Vote on active proposals (true for support, false for against):

```clarity
(contract-call? .Lightdao vote-on-proposal u1 true) ;; Vote yes on proposal #1
```

### Executing Proposals

After voting period ends, execute passed proposals:

```clarity
(contract-call? .Lightdao execute-proposal u1)
```

### Withdrawing Stake

Members can withdraw their staked tokens:

```clarity
(contract-call? .Lightdao withdraw-stake u500000) ;; Withdraw 0.5 STX
```

## 📖 Contract Functions

### Public Functions

| Function | Description |
|----------|-------------|
| `join-dao` | Stake STX tokens to join the DAO |
| `submit-proposal` | Create a new streetlight proposal |
| `vote-on-proposal` | Cast a vote on an active proposal |
| `execute-proposal` | Execute a passed proposal |
| `withdraw-stake` | Withdraw staked tokens |
| `emergency-withdraw` | Admin function to withdraw all funds |
| `update-voting-duration` | Admin function to change voting period |
| `update-vote-threshold` | Admin function to change vote threshold |

### Read-Only Functions

| Function | Description |
|----------|-------------|
| `get-proposal` | Get proposal details by ID |
| `get-vote` | Get voting record for a specific voter |
| `get-member-voting-power` | Get voting power of a member |
| `get-treasury-balance` | Get current treasury balance |
| `get-proposal-count` | Get total number of proposals |
| `get-proposal-status` | Get current status of a proposal |
| `get-dao-stats` | Get overall DAO statistics |

## 🏛️ Contract Parameters

- **Voting Duration**: 1008 blocks (~1 week)
- **Minimum Vote Threshold**: 5 votes required to pass
- **Treasury**: Community-controlled funding pool

## 🔐 Security Features

- **Access Control**: Only members with voting power can participate
- **Emergency Safeguards**: Contract owner can withdraw funds in emergencies
- **Proposal Validation**: Prevents double voting and validates funding requests
- **Time-locked Voting**: Proposals have fixed voting periods

## 📊 Example Workflow

1. 👥 **Join DAO**: Community members stake STX tokens
2. 🏗️ **Submit Proposal**: Member creates streetlight repair proposal
3. 🗳️ **Community Votes**: Members vote during the voting period
4. ✅ **Execute**: If passed, funds are released to the proposer
5. 💡 **Implementation**: Streetlight gets repaired/installed

## 🤝 Contributing

Contributions are welcome! Please feel free to submit pull requests