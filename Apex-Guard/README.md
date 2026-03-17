# Vaultex Wallet Protocol

Vaultex is a non-custodial, AI-augmented Web3 wallet protocol built on the Stacks blockchain. It provides multi-signature transaction governance, real-time AI risk scoring and insights, NFT portfolio tracking, gas optimization controls, rate-limited operations, and a comprehensive on-chain transaction audit trail — with admin-level blacklist enforcement and pausable emergency controls.

---

## Table of Contents

- [Overview](#overview)
- [Constants and Error Codes](#constants-and-error-codes)
- [Data Structures](#data-structures)
- [Read-Only Functions](#read-only-functions)
- [Public Functions](#public-functions)
- [Admin Functions](#admin-functions)
- [Access Control](#access-control)
- [Fee Structure](#fee-structure)
- [Rate Limiting](#rate-limiting)

---

## Overview

Vaultex is deployed as a Clarity smart contract on Stacks. It supports the following core capabilities:

- **Wallet Registration** — Users register wallets with optional AI insights and configurable auto-approval thresholds.
- **Asset Management** — Deposit and withdraw named asset balances tracked per wallet.
- **Transfer Execution** — Execute asset transfers with automatic fee calculation and blacklist enforcement.
- **Multi-Signature Governance** — Enable multi-sig on a wallet and require a configurable number of signatures before execution.
- **AI Insights** — Store and retrieve AI-generated risk assessments and recommendations on-chain.
- **NFT Tracking** — Register and track NFT holdings with appraisal values.
- **Gas Preferences** — Configure per-wallet gas price ceilings and optimization settings.
- **Emergency Controls** — The deployer can pause all contract operations globally.

---

## Constants and Error Codes

| Constant | Value | Description |
|---|---|---|
| `ERR-UNAUTHORIZED-ACCESS` | u100 | Caller lacks permission for the operation |
| `ERR-WALLET-ALREADY-EXISTS` | u101 | A wallet is already registered for this principal |
| `ERR-WALLET-NOT-FOUND` | u102 | No wallet registered for the given principal |
| `ERR-INVALID-AMOUNT-PROVIDED` | u103 | Amount is zero or out of valid range |
| `ERR-INSUFFICIENT-WALLET-BALANCE` | u104 | Wallet balance is too low to complete the operation |
| `ERR-TRANSACTION-EXECUTION-FAILED` | u105 | General transaction execution failure |
| `ERR-RATE-LIMIT-EXCEEDED` | u106 | Request rate limit exceeded for the current window |
| `ERR-CONTRACT-IS-PAUSED` | u107 | Contract is currently paused by the admin |
| `ERR-INVALID-SIGNATURE-THRESHOLD` | u108 | Signature threshold must be between 1 and 10 |
| `ERR-SIGNER-ALREADY-EXISTS` | u109 | Signer is already authorized on this wallet |
| `ERR-SIGNER-NOT-FOUND` | u110 | Specified signer is not found or not authorized |
| `ERR-INVALID-RISK-SCORE-VALUE` | u112 | Risk or confidence score exceeds the maximum of 100 |
| `ERR-ADDRESS-IS-BLACKLISTED` | u113 | Destination address is on the protocol blacklist |
| `ERR-INVALID-INPUT-PROVIDED` | u114 | One or more inputs failed validation |

---

## Data Structures

### registered-wallets

Stores the core state for each registered wallet, keyed by the owner's principal.

| Field | Type | Description |
|---|---|---|
| `wallet-index` | uint | Sequential index assigned at registration |
| `registration-block` | uint | Stacks block height at registration time |
| `last-active-block` | uint | Block height of the most recent wallet activity |
| `lifetime-transaction-count` | uint | Total number of transactions executed |
| `lifetime-transfer-volume` | uint | Cumulative transfer volume across all assets |
| `current-risk-score` | uint | AI-assigned risk score (0–100, default 50) |
| `ai-insights-active` | bool | Whether AI insights are enabled for this wallet |
| `auto-approval-threshold` | uint | Transfer amount below which auto-approval applies |
| `multi-sig-active` | bool | Whether multi-signature governance is enabled |
| `required-signature-count` | uint | Number of signatures required when multi-sig is active |
| `wallet-is-active` | bool | Whether the wallet is currently active |

### asset-balances

Tracks per-asset balances for each wallet owner.

| Field | Type | Description |
|---|---|---|
| `available-balance` | uint | Current available balance for the asset |
| `balance-last-updated-block` | uint | Block height when the balance was last modified |

### wallet-authorized-signers

Records which principals are authorized to sign on behalf of a multi-sig wallet.

| Field | Type | Description |
|---|---|---|
| `is-authorized` | bool | Whether this signer is currently authorized |
| `authorization-block` | uint | Block height when authorization was granted |

### completed-transaction-records

Immutable on-chain record of every completed transfer.

| Field | Type | Description |
|---|---|---|
| `destination-principal` | principal | Transfer recipient |
| `transferred-amount` | uint | Amount sent (excluding fee) |
| `asset-ticker` | string-ascii 12 | Asset identifier |
| `execution-block` | uint | Block height of execution |
| `transaction-category` | string-ascii 20 | User-supplied category label |
| `execution-status` | string-ascii 10 | Status string, e.g. "completed" |
| `gas-units-consumed` | uint | Gas used (tracked as zero currently) |
| `was-ai-recommended` | bool | Whether this transfer followed an AI recommendation |

### wallet-ai-insight-records

Stores AI-generated insights associated with a wallet.

| Field | Type | Description |
|---|---|---|
| `insight-category` | string-ascii 30 | Category label for the insight |
| `computed-risk-level` | uint | Risk level (0–100) |
| `ai-recommendation-text` | string-utf8 256 | Full recommendation text |
| `prediction-confidence-score` | uint | Confidence score (0–100) |
| `insight-created-block` | uint | Block height when the insight was stored |
| `user-acted-on-insight` | bool | Whether the user acted on this insight |

### multi-sig-pending-transactions

Holds pending multi-signature transactions awaiting the required number of approvals.

| Field | Type | Description |
|---|---|---|
| `destination-principal` | principal | Intended transfer recipient |
| `pending-transfer-amount` | uint | Transfer amount pending approval |
| `collected-signatures` | list of up to 10 principals | Signers who have approved so far |
| `total-signatures-collected` | uint | Number of signatures collected |
| `pending-tx-created-block` | uint | Block height when the pending transaction was created |
| `has-been-executed` | bool | Whether this transaction has been finalized |

### wallet-nft-holdings

Tracks NFT ownership per wallet.

| Field | Type | Description |
|---|---|---|
| `acquisition-block` | uint | Block height when the NFT was registered |
| `last-appraised-value` | uint | Most recently recorded appraisal value |

### wallet-gas-preferences

Per-wallet gas configuration.

| Field | Type | Description |
|---|---|---|
| `gas-price-ceiling` | uint | Maximum gas price the wallet will accept |
| `auto-gas-optimization-on` | bool | Whether automatic gas optimization is enabled |
| `batch-transactions-on` | bool | Whether transaction batching is enabled |

---

## Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-wallet-info` | `wallet-principal` | Optional wallet map entry | Returns wallet state for a given principal |
| `get-asset-balance` | `wallet-owner`, `asset-ticker` | Optional balance entry | Returns the available balance of a specific asset |
| `get-transaction-record` | `wallet-principal`, `transaction-index` | Optional transaction record | Returns a completed transaction record by index |
| `get-ai-insight-record` | `wallet-principal`, `insight-index` | Optional insight record | Returns a stored AI insight by index |
| `check-signer-authorization` | `wallet-principal`, `signer-principal` | bool | Returns true if the signer is authorized on the given wallet |
| `get-contract-pause-status` | — | bool | Returns the current pause state of the contract |
| `check-address-blacklist-status` | `target-address` | bool | Returns true if the address is blacklisted |
| `get-registered-wallet-count` | — | uint | Returns the total number of registered wallets |
| `get-processed-transaction-count` | — | uint | Returns the total number of processed transactions |
| `compute-platform-fee` | `transfer-amount` | uint | Returns the fee for a given transfer amount based on current basis points |
| `get-pending-multi-sig-transaction` | `wallet-principal`, `transaction-index` | Optional pending tx | Returns a pending multi-sig transaction by index |
| `get-nft-holding-record` | `wallet-principal`, `nft-contract-principal`, `nft-token-id` | Optional NFT record | Returns NFT holding details |
| `get-gas-preferences` | `wallet-principal` | Optional gas preferences | Returns gas configuration for a wallet |

---

## Public Functions

### register-new-wallet

Registers a new wallet for the calling principal.

**Parameters:**
- `enable-ai-insights` (bool) — Enables AI insight storage for this wallet
- `auto-approval-threshold` (uint) — Must be greater than zero

**Behavior:** Fails if the caller already has a registered wallet, if the contract is paused, if the threshold is zero, or if the rate limit is exceeded. Sets the initial risk score to 50.

---

### update-wallet-preferences

Updates AI insights and auto-approval threshold for the caller's wallet.

**Parameters:**
- `enable-ai-insights` (bool)
- `auto-approval-threshold` (uint) — Must be greater than zero

---

### activate-multi-sig

Enables multi-signature governance on the caller's wallet.

**Parameters:**
- `required-signature-count` (uint) — Must be between 1 and 10 inclusive

---

### add-wallet-signer

Authorizes a new signer on the specified wallet.

**Parameters:**
- `wallet-principal` (principal) — The wallet to add a signer to; caller must be this principal
- `signer-to-add` (principal) — The signer to authorize; cannot be the deployer

---

### remove-wallet-signer

Removes an authorized signer from the specified wallet.

**Parameters:**
- `wallet-principal` (principal) — The wallet to remove a signer from; caller must be this principal
- `signer-to-remove` (principal) — The signer to remove; cannot be the deployer

---

### deposit-asset-funds

Adds to the caller's balance for a given asset.

**Parameters:**
- `asset-ticker` (string-ascii 12) — Non-empty asset identifier
- `deposit-amount` (uint) — Must be greater than zero

---

### withdraw-asset-funds

Reduces the caller's balance for a given asset.

**Parameters:**
- `asset-ticker` (string-ascii 12) — Non-empty asset identifier
- `withdrawal-amount` (uint) — Must be greater than zero and not exceed available balance

---

### execute-asset-transfer

Transfers an asset amount from the caller's balance to a destination principal, deducting the platform fee.

**Parameters:**
- `destination-principal` (principal) — Recipient; cannot be the deployer or a blacklisted address
- `transfer-amount` (uint) — Must be greater than zero
- `asset-ticker` (string-ascii 12) — Non-empty asset identifier
- `transaction-category` (string-ascii 20) — Non-empty category label

**Behavior:** The total deducted from the caller's balance is `transfer-amount + computed-fee`. The transaction is recorded on-chain and the global transaction counter is incremented.

---

### initiate-multi-sig-transfer

Creates a pending multi-sig transaction for the caller's wallet. Multi-sig must be active on the wallet.

**Parameters:**
- `destination-principal` (principal) — Intended recipient; cannot be the deployer
- `transfer-amount` (uint) — Must be greater than zero

**Returns:** The index of the newly created pending transaction.

---

### submit-multi-sig-signature

Adds a signature from an authorized signer to a pending multi-sig transaction.

**Parameters:**
- `wallet-principal` (principal) — The wallet that owns the pending transaction; cannot be the deployer
- `transaction-index` (uint) — Must be greater than zero

**Returns:** `true` if the required signature count has been reached, `false` otherwise.

---

### store-ai-insight

Stores an AI-generated insight for the caller's wallet. AI insights must be enabled on the wallet.

**Parameters:**
- `insight-category` (string-ascii 30) — Non-empty category label
- `computed-risk-level` (uint) — Must be 100 or less
- `ai-recommendation-text` (string-utf8 256) — Non-empty recommendation text
- `prediction-confidence-score` (uint) — Must be 100 or less

---

### update-wallet-risk-score

Updates the caller's wallet risk score.

**Parameters:**
- `updated-risk-score` (uint) — Must be 100 or less

---

### register-nft-holding

Records an NFT holding for the caller's wallet.

**Parameters:**
- `nft-contract-principal` (principal) — NFT contract address; cannot be the deployer
- `nft-token-id` (uint) — Must be greater than zero
- `appraised-value` (uint) — Must be greater than zero

---

### configure-gas-preferences

Sets gas optimization preferences for the caller's wallet.

**Parameters:**
- `gas-price-ceiling` (uint) — Must be greater than zero
- `auto-gas-optimization-on` (bool)
- `batch-transactions-on` (bool)

---

## Admin Functions

These functions are restricted to the deployer principal.

### toggle-protocol-pause

Toggles the global pause state of the contract. When paused, all state-changing operations revert with `ERR-CONTRACT-IS-PAUSED`.

**Returns:** The new pause state (bool).

---

### update-protocol-fee-rate

Updates the platform fee rate.

**Parameters:**
- `updated-fee-basis-points` (uint) — Must be 1000 or less (maximum 10%)

Default is 25 basis points (0.25%).

---

### blacklist-protocol-address

Adds an address to the protocol blacklist, preventing it from being a transfer destination.

**Parameters:**
- `target-address` (principal) — Cannot be the deployer
- `blacklist-reason` (string-utf8 128) — Non-empty reason string

---

### remove-protocol-blacklist-entry

Removes an address from the protocol blacklist.

**Parameters:**
- `target-address` (principal) — Cannot be the deployer

---

## Access Control

| Role | Capabilities |
|---|---|
| Deployer | Toggle pause, update fee rate, blacklist/unblacklist addresses |
| Wallet Owner | Full control over their own wallet, signers, balances, preferences, and transfers |
| Authorized Signer | Can submit signatures for multi-sig transactions on wallets that have authorized them |
| Any Principal | Read-only queries |

The deployer principal cannot be added as an authorized signer, used as a transfer destination, or targeted for blacklisting/removal.

---

## Fee Structure

Platform fees are calculated in basis points:

```
fee = (transfer-amount * platform-fee-basis-points) / 10000
```

The default rate is 25 basis points (0.25%). The maximum allowed rate is 1000 basis points (10%). The fee is deducted from the sender's balance in addition to the transfer amount, so the sender must hold `transfer-amount + fee` before a transfer can proceed.

---

## Rate Limiting

Rate limiting is enforced per principal on deposit and wallet registration operations. Each principal is allowed up to 1000 requests per rolling window of 144 blocks (approximately one day on Stacks). Once a window expires, the counter resets automatically on the next qualifying call.

Exceeding the limit returns `ERR-RATE-LIMIT-EXCEEDED`.