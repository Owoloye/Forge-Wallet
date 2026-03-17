;; vaultex-wallet
;; Vaultex is a non-custodial, AI-augmented Web3 wallet protocol built on Stacks.
;; It provides multi-signature transaction governance, real-time AI risk scoring
;; and insights, NFT portfolio tracking, gas optimization controls, rate-limited
;; operations, and a comprehensive on-chain transaction audit trail - all with
;; admin-level blacklist enforcement and pausable emergency controls.

(define-constant deployer tx-sender)
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-WALLET-ALREADY-EXISTS (err u101))
(define-constant ERR-WALLET-NOT-FOUND (err u102))
(define-constant ERR-INVALID-AMOUNT-PROVIDED (err u103))
(define-constant ERR-INSUFFICIENT-WALLET-BALANCE (err u104))
(define-constant ERR-TRANSACTION-EXECUTION-FAILED (err u105))
(define-constant ERR-RATE-LIMIT-EXCEEDED (err u106))
(define-constant ERR-CONTRACT-IS-PAUSED (err u107))
(define-constant ERR-INVALID-SIGNATURE-THRESHOLD (err u108))
(define-constant ERR-SIGNER-ALREADY-EXISTS (err u109))
(define-constant ERR-SIGNER-NOT-FOUND (err u110))
(define-constant ERR-INVALID-RISK-SCORE-VALUE (err u112))
(define-constant ERR-ADDRESS-IS-BLACKLISTED (err u113))
(define-constant ERR-INVALID-INPUT-PROVIDED (err u114))

(define-data-var is-contract-paused bool false)
(define-data-var registered-wallet-count uint u0)
(define-data-var processed-transaction-count uint u0)
(define-data-var platform-fee-basis-points uint u25)

(define-map registered-wallets
    principal
    {
        wallet-index: uint,
        registration-block: uint,
        last-active-block: uint,
        lifetime-transaction-count: uint,
        lifetime-transfer-volume: uint,
        current-risk-score: uint,
        ai-insights-active: bool,
        auto-approval-threshold: uint,
        multi-sig-active: bool,
        required-signature-count: uint,
        wallet-is-active: bool
    }
)

(define-map asset-balances
    { wallet-owner: principal, asset-ticker: (string-ascii 12) }
    { available-balance: uint, balance-last-updated-block: uint }
)

(define-map wallet-authorized-signers
    { wallet-principal: principal, signer-principal: principal }
    { is-authorized: bool, authorization-block: uint }
)

(define-map completed-transaction-records
    { wallet-principal: principal, transaction-index: uint }
    {
        destination-principal: principal,
        transferred-amount: uint,
        asset-ticker: (string-ascii 12),
        execution-block: uint,
        transaction-category: (string-ascii 20),
        execution-status: (string-ascii 10),
        gas-units-consumed: uint,
        was-ai-recommended: bool
    }
)

(define-map wallet-ai-insight-records
    { wallet-principal: principal, insight-index: uint }
    {
        insight-category: (string-ascii 30),
        computed-risk-level: uint,
        ai-recommendation-text: (string-utf8 256),
        prediction-confidence-score: uint,
        insight-created-block: uint,
        user-acted-on-insight: bool
    }
)

(define-map wallet-rate-limit-tracker
    principal
    { request-count-in-window: uint, rate-window-start-block: uint }
)

(define-map protocol-blacklisted-addresses
    principal
    { address-is-blacklisted: bool, blacklist-reason: (string-utf8 128) }
)

(define-map multi-sig-pending-transactions
    { wallet-principal: principal, transaction-index: uint }
    {
        destination-principal: principal,
        pending-transfer-amount: uint,
        collected-signatures: (list 10 principal),
        total-signatures-collected: uint,
        pending-tx-created-block: uint,
        has-been-executed: bool
    }
)

(define-map wallet-nft-holdings
    { wallet-principal: principal, nft-contract-principal: principal, nft-token-id: uint }
    { acquisition-block: uint, last-appraised-value: uint }
)

(define-map wallet-gas-preferences
    principal
    { gas-price-ceiling: uint, auto-gas-optimization-on: bool, batch-transactions-on: bool }
)

(define-read-only (get-wallet-info (wallet-principal principal))
    (ok (map-get? registered-wallets wallet-principal))
)

(define-read-only (get-asset-balance (wallet-owner principal) (asset-ticker (string-ascii 12)))
    (ok (map-get? asset-balances { wallet-owner: wallet-owner, asset-ticker: asset-ticker }))
)

(define-read-only (get-transaction-record (wallet-principal principal) (transaction-index uint))
    (ok (map-get? completed-transaction-records { wallet-principal: wallet-principal, transaction-index: transaction-index }))
)

(define-read-only (get-ai-insight-record (wallet-principal principal) (insight-index uint))
    (ok (map-get? wallet-ai-insight-records { wallet-principal: wallet-principal, insight-index: insight-index }))
)

(define-read-only (check-signer-authorization (wallet-principal principal) (signer-principal principal))
    (match (map-get? wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: signer-principal })
        signer-entry (ok (get is-authorized signer-entry))
        (ok false)
    )
)

(define-read-only (get-contract-pause-status)
    (ok (var-get is-contract-paused))
)

(define-read-only (check-address-blacklist-status (target-address principal))
    (match (map-get? protocol-blacklisted-addresses target-address)
        blacklist-entry (ok (get address-is-blacklisted blacklist-entry))
        (ok false)
    )
)

(define-read-only (get-registered-wallet-count)
    (ok (var-get registered-wallet-count))
)

(define-read-only (get-processed-transaction-count)
    (ok (var-get processed-transaction-count))
)

(define-read-only (compute-platform-fee (transfer-amount uint))
    (ok (/ (* transfer-amount (var-get platform-fee-basis-points)) u10000))
)

(define-read-only (get-pending-multi-sig-transaction (wallet-principal principal) (transaction-index uint))
    (ok (map-get? multi-sig-pending-transactions { wallet-principal: wallet-principal, transaction-index: transaction-index }))
)

(define-read-only (get-nft-holding-record (wallet-principal principal) (nft-contract-principal principal) (nft-token-id uint))
    (ok (map-get? wallet-nft-holdings { wallet-principal: wallet-principal, nft-contract-principal: nft-contract-principal, nft-token-id: nft-token-id }))
)

(define-read-only (get-gas-preferences (wallet-principal principal))
    (ok (map-get? wallet-gas-preferences wallet-principal))
)

(define-private (enforce-rate-limit (requesting-principal principal))
    (let (
        (current-block stacks-block-height)
        (rate-entry (default-to { request-count-in-window: u0, rate-window-start-block: current-block } (map-get? wallet-rate-limit-tracker requesting-principal)))
        (blocks-per-day u144)
    )
        (if (> (- current-block (get rate-window-start-block rate-entry)) blocks-per-day)
            (begin
                (map-set wallet-rate-limit-tracker requesting-principal { request-count-in-window: u1, rate-window-start-block: current-block })
                (ok true)
            )
            (if (< (get request-count-in-window rate-entry) u1000)
                (begin
                    (map-set wallet-rate-limit-tracker requesting-principal {
                        request-count-in-window: (+ (get request-count-in-window rate-entry) u1),
                        rate-window-start-block: (get rate-window-start-block rate-entry)
                    })
                    (ok true)
                )
                ERR-RATE-LIMIT-EXCEEDED
            )
        )
    )
)

(define-public (register-new-wallet (enable-ai-insights bool) (auto-approval-threshold uint))
    (let (
        (calling-principal tx-sender)
        (existing-wallet-entry (map-get? registered-wallets calling-principal))
        (next-wallet-index (+ (var-get registered-wallet-count) u1))
    )
        (asserts! (is-none existing-wallet-entry) ERR-WALLET-ALREADY-EXISTS)
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (> auto-approval-threshold u0) ERR-INVALID-AMOUNT-PROVIDED)
        (try! (enforce-rate-limit calling-principal))

        (map-set registered-wallets calling-principal {
            wallet-index: next-wallet-index,
            registration-block: stacks-block-height,
            last-active-block: stacks-block-height,
            lifetime-transaction-count: u0,
            lifetime-transfer-volume: u0,
            current-risk-score: u50,
            ai-insights-active: enable-ai-insights,
            auto-approval-threshold: auto-approval-threshold,
            multi-sig-active: false,
            required-signature-count: u1,
            wallet-is-active: true
        })
        (var-set registered-wallet-count next-wallet-index)
        (ok next-wallet-index)
    )
)

(define-public (update-wallet-preferences (enable-ai-insights bool) (auto-approval-threshold uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (> auto-approval-threshold u0) ERR-INVALID-AMOUNT-PROVIDED)

        (map-set registered-wallets calling-principal (merge wallet-entry {
            ai-insights-active: enable-ai-insights,
            auto-approval-threshold: auto-approval-threshold,
            last-active-block: stacks-block-height
        }))
        (ok true)
    )
)

(define-public (activate-multi-sig (required-signature-count uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (and (> required-signature-count u0) (<= required-signature-count u10)) ERR-INVALID-SIGNATURE-THRESHOLD)

        (map-set registered-wallets calling-principal (merge wallet-entry {
            multi-sig-active: true,
            required-signature-count: required-signature-count,
            last-active-block: stacks-block-height
        }))
        (ok true)
    )
)

(define-public (add-wallet-signer (wallet-principal principal) (signer-to-add principal))
    (let (
        (calling-principal tx-sender)
        (existing-signer-entry (map-get? wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: signer-to-add }))
    )
        (asserts! (is-eq calling-principal wallet-principal) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (is-none existing-signer-entry) ERR-SIGNER-ALREADY-EXISTS)
        (asserts! (not (is-eq signer-to-add deployer)) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (is-some (map-get? registered-wallets wallet-principal)) ERR-WALLET-NOT-FOUND)

        (map-set wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: signer-to-add } {
            is-authorized: true,
            authorization-block: stacks-block-height
        })
        (ok true)
    )
)

(define-public (remove-wallet-signer (wallet-principal principal) (signer-to-remove principal))
    (let (
        (calling-principal tx-sender)
        (signer-entry (unwrap! (map-get? wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: signer-to-remove }) ERR-SIGNER-NOT-FOUND))
    )
        (asserts! (is-eq calling-principal wallet-principal) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (not (is-eq signer-to-remove deployer)) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (get is-authorized signer-entry) ERR-SIGNER-NOT-FOUND)

        (map-delete wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: signer-to-remove })
        (ok true)
    )
)

(define-public (deposit-asset-funds (asset-ticker (string-ascii 12)) (deposit-amount uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
        (existing-balance-entry (default-to { available-balance: u0, balance-last-updated-block: stacks-block-height }
            (map-get? asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker })))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (> deposit-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (> (len asset-ticker) u0) ERR-INVALID-INPUT-PROVIDED)
        (try! (enforce-rate-limit calling-principal))

        (map-set asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker } {
            available-balance: (+ (get available-balance existing-balance-entry) deposit-amount),
            balance-last-updated-block: stacks-block-height
        })
        (map-set registered-wallets calling-principal (merge wallet-entry {
            last-active-block: stacks-block-height,
            lifetime-transfer-volume: (+ (get lifetime-transfer-volume wallet-entry) deposit-amount)
        }))
        (ok true)
    )
)

(define-public (withdraw-asset-funds (asset-ticker (string-ascii 12)) (withdrawal-amount uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
        (balance-entry (unwrap! (map-get? asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker }) ERR-INSUFFICIENT-WALLET-BALANCE))
        (current-available-balance (get available-balance balance-entry))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (>= current-available-balance withdrawal-amount) ERR-INSUFFICIENT-WALLET-BALANCE)
        (asserts! (> withdrawal-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (> (len asset-ticker) u0) ERR-INVALID-INPUT-PROVIDED)

        (map-set asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker } {
            available-balance: (- current-available-balance withdrawal-amount),
            balance-last-updated-block: stacks-block-height
        })
        (map-set registered-wallets calling-principal (merge wallet-entry {
            last-active-block: stacks-block-height
        }))
        (ok true)
    )
)

(define-public (execute-asset-transfer (destination-principal principal) (transfer-amount uint) (asset-ticker (string-ascii 12)) (transaction-category (string-ascii 20)))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
        (balance-entry (unwrap! (map-get? asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker }) ERR-INSUFFICIENT-WALLET-BALANCE))
        (current-available-balance (get available-balance balance-entry))
        (current-transaction-count (get lifetime-transaction-count wallet-entry))
        (next-transaction-index (+ current-transaction-count u1))
        (computed-fee (unwrap! (compute-platform-fee transfer-amount) ERR-TRANSACTION-EXECUTION-FAILED))
        (total-deduction-amount (+ transfer-amount computed-fee))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (>= current-available-balance total-deduction-amount) ERR-INSUFFICIENT-WALLET-BALANCE)
        (asserts! (> transfer-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (> (len asset-ticker) u0) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (> (len transaction-category) u0) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (not (is-eq destination-principal deployer)) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (not (unwrap! (check-address-blacklist-status destination-principal) ERR-TRANSACTION-EXECUTION-FAILED)) ERR-ADDRESS-IS-BLACKLISTED)

        (map-set asset-balances { wallet-owner: calling-principal, asset-ticker: asset-ticker } {
            available-balance: (- current-available-balance total-deduction-amount),
            balance-last-updated-block: stacks-block-height
        })
        (map-set completed-transaction-records { wallet-principal: calling-principal, transaction-index: next-transaction-index } {
            destination-principal: destination-principal,
            transferred-amount: transfer-amount,
            asset-ticker: asset-ticker,
            execution-block: stacks-block-height,
            transaction-category: transaction-category,
            execution-status: "completed",
            gas-units-consumed: u0,
            was-ai-recommended: false
        })
        (map-set registered-wallets calling-principal (merge wallet-entry {
            lifetime-transaction-count: next-transaction-index,
            last-active-block: stacks-block-height,
            lifetime-transfer-volume: (+ (get lifetime-transfer-volume wallet-entry) transfer-amount)
        }))
        (var-set processed-transaction-count (+ (var-get processed-transaction-count) u1))
        (ok next-transaction-index)
    )
)

(define-public (initiate-multi-sig-transfer (destination-principal principal) (transfer-amount uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
        (next-transaction-index (+ (get lifetime-transaction-count wallet-entry) u1))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (get multi-sig-active wallet-entry) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> transfer-amount u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (not (is-eq destination-principal deployer)) ERR-INVALID-INPUT-PROVIDED)

        (map-set multi-sig-pending-transactions { wallet-principal: calling-principal, transaction-index: next-transaction-index } {
            destination-principal: destination-principal,
            pending-transfer-amount: transfer-amount,
            collected-signatures: (list calling-principal),
            total-signatures-collected: u1,
            pending-tx-created-block: stacks-block-height,
            has-been-executed: false
        })
        (ok next-transaction-index)
    )
)

(define-public (submit-multi-sig-signature (wallet-principal principal) (transaction-index uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets wallet-principal) ERR-WALLET-NOT-FOUND))
        (signer-auth-entry (unwrap! (map-get? wallet-authorized-signers { wallet-principal: wallet-principal, signer-principal: calling-principal }) ERR-UNAUTHORIZED-ACCESS))
        (pending-tx-entry (unwrap! (map-get? multi-sig-pending-transactions { wallet-principal: wallet-principal, transaction-index: transaction-index }) ERR-TRANSACTION-EXECUTION-FAILED))
        (existing-collected-signatures (get collected-signatures pending-tx-entry))
        (current-signature-count (get total-signatures-collected pending-tx-entry))
        (required-signature-count (get required-signature-count wallet-entry))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (get is-authorized signer-auth-entry) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (get has-been-executed pending-tx-entry)) ERR-TRANSACTION-EXECUTION-FAILED)
        (asserts! (> transaction-index u0) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (not (is-eq wallet-principal deployer)) ERR-INVALID-INPUT-PROVIDED)

        (map-set multi-sig-pending-transactions { wallet-principal: wallet-principal, transaction-index: transaction-index }
            (merge pending-tx-entry {
                collected-signatures: (unwrap! (as-max-len? (append existing-collected-signatures calling-principal) u10) ERR-TRANSACTION-EXECUTION-FAILED),
                total-signatures-collected: (+ current-signature-count u1)
            })
        )
        (if (>= (+ current-signature-count u1) required-signature-count)
            (ok true)
            (ok false)
        )
    )
)

(define-public (store-ai-insight (insight-category (string-ascii 30)) (computed-risk-level uint) (ai-recommendation-text (string-utf8 256)) (prediction-confidence-score uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
        (next-insight-index (+ (get lifetime-transaction-count wallet-entry) u1))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (get ai-insights-active wallet-entry) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (<= computed-risk-level u100) ERR-INVALID-RISK-SCORE-VALUE)
        (asserts! (<= prediction-confidence-score u100) ERR-INVALID-RISK-SCORE-VALUE)
        (asserts! (> (len insight-category) u0) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (> (len ai-recommendation-text) u0) ERR-INVALID-INPUT-PROVIDED)

        (map-set wallet-ai-insight-records { wallet-principal: calling-principal, insight-index: next-insight-index } {
            insight-category: insight-category,
            computed-risk-level: computed-risk-level,
            ai-recommendation-text: ai-recommendation-text,
            prediction-confidence-score: prediction-confidence-score,
            insight-created-block: stacks-block-height,
            user-acted-on-insight: false
        })
        (ok next-insight-index)
    )
)

(define-public (update-wallet-risk-score (updated-risk-score uint))
    (let (
        (calling-principal tx-sender)
        (wallet-entry (unwrap! (map-get? registered-wallets calling-principal) ERR-WALLET-NOT-FOUND))
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (<= updated-risk-score u100) ERR-INVALID-RISK-SCORE-VALUE)

        (map-set registered-wallets calling-principal (merge wallet-entry {
            current-risk-score: updated-risk-score,
            last-active-block: stacks-block-height
        }))
        (ok true)
    )
)

(define-public (register-nft-holding (nft-contract-principal principal) (nft-token-id uint) (appraised-value uint))
    (let (
        (calling-principal tx-sender)
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (is-some (map-get? registered-wallets calling-principal)) ERR-WALLET-NOT-FOUND)
        (asserts! (> nft-token-id u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (> appraised-value u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (not (is-eq nft-contract-principal deployer)) ERR-INVALID-INPUT-PROVIDED)

        (map-set wallet-nft-holdings {
            wallet-principal: calling-principal,
            nft-contract-principal: nft-contract-principal,
            nft-token-id: nft-token-id
        } {
            acquisition-block: stacks-block-height,
            last-appraised-value: appraised-value
        })
        (ok true)
    )
)

(define-public (configure-gas-preferences (gas-price-ceiling uint) (auto-gas-optimization-on bool) (batch-transactions-on bool))
    (let (
        (calling-principal tx-sender)
    )
        (asserts! (not (var-get is-contract-paused)) ERR-CONTRACT-IS-PAUSED)
        (asserts! (> gas-price-ceiling u0) ERR-INVALID-AMOUNT-PROVIDED)
        (asserts! (is-some (map-get? registered-wallets calling-principal)) ERR-WALLET-NOT-FOUND)

        (map-set wallet-gas-preferences calling-principal {
            gas-price-ceiling: gas-price-ceiling,
            auto-gas-optimization-on: auto-gas-optimization-on,
            batch-transactions-on: batch-transactions-on
        })
        (ok true)
    )
)

(define-public (toggle-protocol-pause)
    (begin
        (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
        (var-set is-contract-paused (not (var-get is-contract-paused)))
        (ok (var-get is-contract-paused))
    )
)

(define-public (update-protocol-fee-rate (updated-fee-basis-points uint))
    (begin
        (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (<= updated-fee-basis-points u1000) ERR-INVALID-AMOUNT-PROVIDED)
        (var-set platform-fee-basis-points updated-fee-basis-points)
        (ok true)
    )
)

(define-public (blacklist-protocol-address (target-address principal) (blacklist-reason (string-utf8 128)))
    (begin
        (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (is-eq target-address deployer)) ERR-INVALID-INPUT-PROVIDED)
        (asserts! (> (len blacklist-reason) u0) ERR-INVALID-INPUT-PROVIDED)
        (map-set protocol-blacklisted-addresses target-address {
            address-is-blacklisted: true,
            blacklist-reason: blacklist-reason
        })
        (ok true)
    )
)

(define-public (remove-protocol-blacklist-entry (target-address principal))
    (begin
        (asserts! (is-eq tx-sender deployer) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (is-eq target-address deployer)) ERR-INVALID-INPUT-PROVIDED)
        (map-delete protocol-blacklisted-addresses target-address)
        (ok true)
    )
)