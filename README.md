# 🎟️ Raffle Smart Contract (Foundry + Chainlink VRF v2.5)

## 📌 Overview

This project implements a **fully decentralized raffle (lottery) system** using **Solidity**, **Foundry**, and **Chainlink VRF v2.5** to guarantee **provably fair and verifiable randomness**.

Users can enter the raffle by paying a minimum amount of ETH. After a predefined time interval, the contract automatically selects a winner using Chainlink VRF and transfers the entire prize pool to the winner.

---

## 🧱 Tech Stack

* **Solidity `^0.8.19`**
* **Foundry (Forge, Cast, Anvil)**
* **Chainlink VRF v2.5**
* **Chainlink Automation (Upkeep pattern)**
* **VRFCoordinator v2.5 Mock (testing)**
* **Modular & network-aware architecture**

---

## 🧠 System Architecture

```
raffle/
├── src/
│   └── Raffle.sol
├── test/
│   └── RaffleTest.t.sol
├── script/
│   ├── DeployRaffle.s.sol
│   ├── HelperConfig.s.sol
│   └── Interactions.s.sol
└── README.md
```

---

## 📜 Smart Contract: `Raffle.sol`

### 🎯 Purpose

The `Raffle` contract manages a decentralized raffle with:

* ETH-based entry
* Time-based execution
* Automated upkeep checks
* Verifiable randomness via Chainlink VRF v2.5

---

### 🔐 Contract States

```solidity
enum RaffleState {
    OPEN,
    CALCULATING
}
```

| State         | Description                  |
| ------------- | ---------------------------- |
| `OPEN`        | Users can enter the raffle   |
| `CALCULATING` | Winner selection in progress |

---

### 💰 Entering the Raffle

```solidity
function enterRaffle() external payable
```

Requirements:

* `msg.value >= entranceFee`
* Raffle state must be `OPEN`

Behavior:

* Registers the participant
* Emits `RaffleEntered`

Custom errors:

* `Raffle__SendMoreToEnterRaffle`
* `Raffle__NotOpen`

---

### ⏱️ Automation Logic (Chainlink Automation Pattern)

#### `checkUpkeep`

Determines whether the raffle is ready to pick a winner. Returns `true` only if:

1. The time interval has passed
2. The raffle is open
3. The contract has ETH balance
4. There is at least one participant

```solidity
function checkUpkeep(...) returns (bool upkeepNeeded)
```

---

#### `performUpkeep`

If `checkUpkeep` returns `true`:

* Sets raffle state to `CALCULATING`
* Requests a random number from Chainlink VRF v2.5
* Emits `RequestedRaffleWinner`

Reverts with:

* `Raffle__UpkeepNotNeeded`

---

### 🎲 Randomness with Chainlink VRF v2.5

```solidity
function fulfillRandomWords(uint256, uint256[] calldata randomWords)
```

Workflow:

1. Computes the winner index using modulo
2. Stores the recent winner
3. Resets raffle state and players
4. Updates the timestamp
5. Transfers the full balance to the winner
6. Emits `WinnerPicked`

Error handling:

* `Raffle__TransferError`

---

### 📡 Events

```solidity
event RaffleEntered(address indexed player);
event RequestedRaffleWinner(uint256 indexed requestId);
event WinnerPicked(address indexed winner);
```

---

### 🔎 Public Getters

* `getEntranceFee()`
* `getRaffleState()`
* `getPlayer(uint256)`
* `getLastTimeStamp()`
* `getRecentWinner()`

---

## 🧪 Tests: `RaffleTest.t.sol`

### 🛠️ Tooling

* `forge-std/Test`
* Foundry VM cheatcodes
* `VRFCoordinatorV2_5Mock`

---

### ✅ Covered Scenarios

#### Initialization

* Raffle starts in `OPEN` state

#### Entering the Raffle

* Reverts if insufficient ETH is sent
* Stores participants correctly
* Emits `RaffleEntered`
* Blocks entries during winner calculation

#### `checkUpkeep`

* Returns `false` when:

  * No balance
  * No players
  * Interval not passed
  * Raffle is not open
* Returns `true` when all conditions are met

#### `performUpkeep`

* Executes only when `checkUpkeep == true`
* Transitions state to `CALCULATING`
* Emits a valid VRF request ID

#### `fulfillRandomWords`

* Cannot be called before `performUpkeep`
* Selects a valid winner
* Resets raffle state and players
* Transfers prize correctly
* Updates timestamp

---

## 📦 Scripts

### 🚀 `DeployRaffle.s.sol`

* Deploys the `Raffle` contract
* Uses network-based configuration
* Supports local, testnet, and mainnet deployments

---

### ⚙️ `HelperConfig.s.sol`

Provides per-network configuration:

* `entranceFee`
* `interval`
* `vrfCoordinator`
* `gasLane`
* `callbackGasLimit`
* `subscriptionId`

Automatically deploys mocks on local networks.

---

### 🔁 `Interactions.s.sol`

Utility scripts for:

* Creating and funding VRF subscriptions
* Adding consumers
* Manual contract interaction and testing

---

## ▶️ Running the Project

### Install dependencies

```bash
forge install
```

### Run tests

```bash
forge test
```

### Verbose test output

```bash
forge test -vvv
```

### Local deployment

```bash
anvil
forge script script/DeployRaffle.s.sol --rpc-url http://localhost:8545 --broadcast
```

---

## 🔐 Security & Best Practices

* Custom errors for gas efficiency
* Checks-Effects-Interactions pattern
* Provably fair randomness
* `immutable` state variables
* Comprehensive unit and integration tests

---

## 👤 Author

**Samir Ben Bouker**
Smart Contract Developer
Solidity · Foundry · Chainlink · DeFi · Security

---

Si quieres, puedo ayudarte ahora a:

* **resolver el conflicto del README y continuar el rebase**
* **mejorarlo para auditorías**
* **añadir diagramas o badges**
* **optimizarlo para recruiters**

Dime qué quieres pulir y lo dejamos perfecto 🚀
