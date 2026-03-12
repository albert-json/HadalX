;; HadalX - Synthetic Asset Contract
;; Deep-ocean exploration sector exposure
;; A synthetic asset that tracks the deep-ocean exploration sector,
;; allowing users to mint, redeem, and trade synthetic exposure
;; to deep-sea exploration activities and assets.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-AUTHORIZED        (err u101))
(define-constant ERR-PAUSED                (err u102))
(define-constant ERR-INVALID-AMOUNT        (err u103))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u104))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u105))
(define-constant ERR-BELOW-MIN-COLLATERAL  (err u106))
(define-constant ERR-POSITION-NOT-FOUND    (err u107))
(define-constant ERR-ORACLE-STALE          (err u108))
(define-constant ERR-ORACLE-NOT-SET        (err u109))
(define-constant ERR-LIQUIDATION-NOT-ALLOWED (err u110))
(define-constant ERR-TRANSFER-FAILED       (err u111))
(define-constant ERR-ZERO-PRICE            (err u112))
(define-constant ERR-ALREADY-INITIALIZED   (err u113))
(define-constant ERR-EXCEEDS-CAP           (err u114))
(define-constant ERR-SELF-TRANSFER         (err u115))

;; Collateral ratio constants (basis points, 10000 = 100%)
;; Minimum collateral ratio to open a position: 150%
(define-constant MIN-COLLATERAL-RATIO u15000)
;; Liquidation threshold: 120%
(define-constant LIQUIDATION-RATIO u12000)
;; Liquidation penalty: 10%
(define-constant LIQUIDATION-PENALTY u1000)
;; Protocol fee on minting/redeeming: 0.3%
(define-constant PROTOCOL-FEE-BPS u30)
;; Basis points denominator
(define-constant BPS-DENOMINATOR u10000)
;; Oracle staleness threshold: ~1 hour in blocks (~144 blocks at 25s/block)
(define-constant ORACLE-STALENESS-THRESHOLD u144)
;; Max supply cap for synthetic asset (1 billion units, 6 decimals)
(define-constant MAX-SUPPLY u1000000000000000)
;; Precision multiplier (6 decimal places)
(define-constant PRECISION u1000000)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var contract-paused bool false)
(define-data-var total-supply uint u0)
(define-data-var total-collateral uint u0)
(define-data-var fee-recipient principal CONTRACT-OWNER)
(define-data-var accumulated-fees uint u0)
(define-data-var oracle-price uint u0)
(define-data-var oracle-last-update uint u0)
(define-data-var oracle-address principal CONTRACT-OWNER)
(define-data-var initialized bool false)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Synthetic token balances
(define-map balances principal uint)

;; Allowances for delegated transfers
(define-map allowances
  { owner: principal, spender: principal }
  uint
)

;; Collateralized positions
;; Each user can hold one position with collateral (in uSTX) and minted synth tokens
(define-map positions
  principal
  {
    collateral: uint,       ;; collateral in uSTX
    minted: uint,           ;; synthetic tokens minted
    opened-at: uint         ;; stacks-block-height when position opened
  }
)

;; Authorized price feed operators
(define-map price-feed-operators principal bool)

;; ============================================================
;; SIP-010 TOKEN TRAIT FUNCTIONS
;; ============================================================

;; Transfer synthetic tokens
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq sender recipient)) ERR-SELF-TRANSFER)
    (let ((sender-balance (get-balance-of sender)))
      (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
      (map-set balances sender (- sender-balance amount))
      (map-set balances recipient (+ (get-balance-of recipient) amount))
      (match memo m (begin (print m) true) true)
      (print { event: "transfer", from: sender, to: recipient, amount: amount })
      (ok true)
    )
  )
)

;; Get token name
(define-read-only (get-name)
  (ok "HadalX")
)

;; Get token symbol
(define-read-only (get-symbol)
  (ok "HDALX")
)

;; Get token decimals
(define-read-only (get-decimals)
  (ok u6)
)

;; Get balance of a principal
(define-read-only (get-balance (who principal))
  (ok (get-balance-of who))
)

;; Get total supply
(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

;; Get token URI
(define-read-only (get-token-uri)
  (ok (some u"https://hadalx.io/metadata/token.json"))
)

;; ============================================================
;; INTERNAL HELPERS
;; ============================================================

(define-private (get-balance-of (who principal))
  (default-to u0 (map-get? balances who))
)

;; Compute fee amount from a value using basis points
(define-private (compute-fee (amount uint))
  (/ (* amount PROTOCOL-FEE-BPS) BPS-DENOMINATOR)
)

;; Check if oracle price is fresh
(define-private (is-oracle-fresh)
  (let ((last-update (var-get oracle-last-update)))
    (and
      (> last-update u0)
      (<= (- stacks-block-height last-update) ORACLE-STALENESS-THRESHOLD)
    )
  )
)

;; Compute collateral ratio in basis points
;; collateral (uSTX) * price (uSTX per PRECISION synth) / minted (synth units)
;; Returns ratio in BPS (10000 = 100%)
(define-private (compute-collateral-ratio (collateral uint) (minted uint) (price uint))
  (if (or (is-eq minted u0) (is-eq price u0))
    u0
    ;; ratio = (collateral * BPS-DENOMINATOR * PRECISION) / (minted * price)
    ;; We keep precision by multiplying collateral by PRECISION and BPS-DENOMINATOR
    (/ (* collateral (* BPS-DENOMINATOR PRECISION)) (* minted price))
  )
)

;; Mint internal: increase supply and update balance
(define-private (mint-tokens (recipient principal) (amount uint))
  (begin
    (map-set balances recipient (+ (get-balance-of recipient) amount))
    (var-set total-supply (+ (var-get total-supply) amount))
  )
)

;; Burn internal: decrease supply and update balance
(define-private (burn-tokens (owner principal) (amount uint))
  (begin
    (map-set balances owner (- (get-balance-of owner) amount))
    (var-set total-supply (- (var-get total-supply) amount))
  )
)

;; Transfer STX from contract to recipient
(define-private (transfer-stx-out (recipient principal) (amount uint))
  (as-contract (stx-transfer? amount tx-sender recipient))
)

;; ============================================================
;; INITIALIZATION
;; ============================================================

(define-public (initialize (initial-oracle principal) (fee-recv principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (not (var-get initialized)) ERR-ALREADY-INITIALIZED)
    (var-set oracle-address initial-oracle)
    (var-set fee-recipient fee-recv)
    (map-set price-feed-operators initial-oracle true)
    (var-set initialized true)
    (print { event: "initialized", oracle: initial-oracle, fee-recipient: fee-recv })
    (ok true)
  )
)

;; ============================================================
;; ORACLE / PRICE FEED
;; ============================================================

;; Set the price of synthetic asset in uSTX per PRECISION units
;; Only authorized price feed operators can call this
(define-public (set-price (new-price uint))
  (begin
    (asserts! (default-to false (map-get? price-feed-operators tx-sender)) ERR-NOT-AUTHORIZED)
    (asserts! (> new-price u0) ERR-ZERO-PRICE)
    (var-set oracle-price new-price)
    (var-set oracle-last-update stacks-block-height)
    (print { event: "price-updated", price: new-price, block: stacks-block-height, reporter: tx-sender })
    (ok true)
  )
)

;; Add or remove a price feed operator (owner only)
(define-public (set-price-feed-operator (operator principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (map-set price-feed-operators operator authorized)
    (print { event: "operator-updated", operator: operator, authorized: authorized })
    (ok true)
  )
)

;; Read current oracle price
(define-read-only (get-oracle-price)
  (ok {
    price: (var-get oracle-price),
    last-update: (var-get oracle-last-update),
    is-fresh: (is-oracle-fresh)
  })
)

;; ============================================================
;; POSITION MANAGEMENT - MINTING
;; ============================================================

;; Open or add to a collateralized position and mint synthetic tokens.
;; - collateral-amount: uSTX sent as collateral (must match stx-transfer)
;; - synth-amount: amount of HDALX tokens to mint
;; Caller must send exactly collateral-amount uSTX to the contract.
(define-public (mint (collateral-amount uint) (synth-amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> collateral-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> synth-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)

    (let (
      (price (var-get oracle-price))
      (fee (compute-fee synth-amount))
      (net-minted (- synth-amount fee))
      (current-position (default-to
        { collateral: u0, minted: u0, opened-at: stacks-block-height }
        (map-get? positions tx-sender)
      ))
      (new-collateral (+ (get collateral current-position) collateral-amount))
      (new-minted (+ (get minted current-position) synth-amount))
    )
      (asserts! (> price u0) ERR-ORACLE-NOT-SET)
      (asserts! (<= (+ (var-get total-supply) synth-amount) MAX-SUPPLY) ERR-EXCEEDS-CAP)

      ;; Verify collateral ratio after the new position
      (let ((ratio (compute-collateral-ratio new-collateral new-minted price)))
        (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-BELOW-MIN-COLLATERAL)
      )

      ;; Accept STX collateral from caller
      (try! (stx-transfer? collateral-amount tx-sender (as-contract tx-sender)))

      ;; Update position
      (map-set positions tx-sender {
        collateral: new-collateral,
        minted: new-minted,
        opened-at: (get opened-at current-position)
      })

      ;; Mint net tokens to caller, fee tokens to fee recipient
      (mint-tokens tx-sender net-minted)
      (mint-tokens (var-get fee-recipient) fee)

      ;; Update global accounting
      (var-set total-collateral (+ (var-get total-collateral) collateral-amount))
      (var-set accumulated-fees (+ (var-get accumulated-fees) fee))

      (print {
        event: "mint",
        minter: tx-sender,
        collateral: collateral-amount,
        synth-minted: synth-amount,
        net-minted: net-minted,
        fee: fee,
        block: stacks-block-height
      })
      (ok { minted: net-minted, fee: fee })
    )
  )
)

;; ============================================================
;; POSITION MANAGEMENT - REDEEMING
;; ============================================================

;; Burn synthetic tokens and reclaim proportional collateral.
;; - burn-amount: amount of HDALX tokens to burn
(define-public (redeem (burn-amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> burn-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)

    (let (
      (position (unwrap! (map-get? positions tx-sender) ERR-POSITION-NOT-FOUND))
      (current-minted (get minted position))
      (current-collateral (get collateral position))
    )
      (asserts! (>= (get-balance-of tx-sender) burn-amount) ERR-INSUFFICIENT-BALANCE)
      (asserts! (>= current-minted burn-amount) ERR-INSUFFICIENT-BALANCE)

      ;; Proportional collateral to return: (burn-amount / current-minted) * current-collateral
      (let (
        (collateral-to-return (/ (* burn-amount current-collateral) current-minted))
        (fee (compute-fee collateral-to-return))
        (net-collateral (- collateral-to-return fee))
        (remaining-minted (- current-minted burn-amount))
        (remaining-collateral (- current-collateral collateral-to-return))
        (price (var-get oracle-price))
      )
        ;; If there is remaining position, check it stays above minimum collateral threshold
        (if (> remaining-minted u0)
          (let ((ratio (compute-collateral-ratio remaining-collateral remaining-minted price)))
            (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-BELOW-MIN-COLLATERAL)
          )
          true
        )

        ;; Burn the tokens
        (burn-tokens tx-sender burn-amount)

        ;; Update or delete position
        (if (is-eq remaining-minted u0)
          (map-delete positions tx-sender)
          (map-set positions tx-sender {
            collateral: remaining-collateral,
            minted: remaining-minted,
            opened-at: (get opened-at position)
          })
        )

        ;; Collect fee portion to fee recipient balance
        (var-set accumulated-fees (+ (var-get accumulated-fees) fee))

        ;; Transfer collateral fee portion to fee recipient
        (try! (transfer-stx-out (var-get fee-recipient) fee))

        ;; Return net collateral to caller
        (try! (transfer-stx-out tx-sender net-collateral))

        ;; Update global accounting
        (var-set total-collateral (- (var-get total-collateral) collateral-to-return))

        (print {
          event: "redeem",
          redeemer: tx-sender,
          burned: burn-amount,
          collateral-returned: net-collateral,
          fee: fee,
          block: stacks-block-height
        })
        (ok { collateral-returned: net-collateral, fee: fee })
      )
    )
  )
)

;; ============================================================
;; ADD / REMOVE COLLATERAL
;; ============================================================

;; Add extra collateral to an existing position without minting more synths.
(define-public (add-collateral (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)

    (let ((position (unwrap! (map-get? positions tx-sender) ERR-POSITION-NOT-FOUND)))
      (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

      (map-set positions tx-sender {
        collateral: (+ (get collateral position) amount),
        minted: (get minted position),
        opened-at: (get opened-at position)
      })

      (var-set total-collateral (+ (var-get total-collateral) amount))

      (print {
        event: "add-collateral",
        user: tx-sender,
        amount: amount,
        new-collateral: (+ (get collateral position) amount)
      })
      (ok true)
    )
  )
)

;; Remove excess collateral from a position as long as it stays above MIN-COLLATERAL-RATIO.
(define-public (remove-collateral (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)

    (let (
      (position (unwrap! (map-get? positions tx-sender) ERR-POSITION-NOT-FOUND))
      (current-collateral (get collateral position))
      (current-minted (get minted position))
      (price (var-get oracle-price))
    )
      (asserts! (> current-collateral amount) ERR-INSUFFICIENT-COLLATERAL)

      (let (
        (new-collateral (- current-collateral amount))
        (ratio (compute-collateral-ratio new-collateral current-minted price))
      )
        (asserts! (>= ratio MIN-COLLATERAL-RATIO) ERR-BELOW-MIN-COLLATERAL)

        (map-set positions tx-sender {
          collateral: new-collateral,
          minted: current-minted,
          opened-at: (get opened-at position)
        })

        (var-set total-collateral (- (var-get total-collateral) amount))

        (try! (transfer-stx-out tx-sender amount))

        (print {
          event: "remove-collateral",
          user: tx-sender,
          amount: amount,
          new-collateral: new-collateral
        })
        (ok true)
      )
    )
  )
)

;; ============================================================
;; LIQUIDATION
;; ============================================================

;; Liquidate an undercollateralized position.
;; The liquidator burns synthetic tokens on behalf of the underwater position owner
;; and receives the collateral at a discount (liquidation penalty applied).
;; - position-owner: the principal whose position is being liquidated
;; - repay-amount: amount of HDALX to repay/burn
(define-public (liquidate (position-owner principal) (repay-amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> repay-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-oracle-fresh) ERR-ORACLE-STALE)
    (asserts! (not (is-eq tx-sender position-owner)) ERR-NOT-AUTHORIZED)

    (let (
      (position (unwrap! (map-get? positions position-owner) ERR-POSITION-NOT-FOUND))
      (current-collateral (get collateral position))
      (current-minted (get minted position))
      (price (var-get oracle-price))
    )
      ;; Confirm position is below liquidation threshold
      (let ((ratio (compute-collateral-ratio current-collateral current-minted price)))
        (asserts! (< ratio LIQUIDATION-RATIO) ERR-LIQUIDATION-NOT-ALLOWED)
      )

      (asserts! (<= repay-amount current-minted) ERR-INVALID-AMOUNT)
      (asserts! (>= (get-balance-of tx-sender) repay-amount) ERR-INSUFFICIENT-BALANCE)

      ;; Collateral seized: proportional collateral + liquidation bonus
      ;; seized = (repay-amount / current-minted) * current-collateral * (1 + LIQUIDATION-PENALTY/BPS)
      (let (
        (base-collateral (/ (* repay-amount current-collateral) current-minted))
        (bonus (/ (* base-collateral LIQUIDATION-PENALTY) BPS-DENOMINATOR))
        (seized-collateral (+ base-collateral bonus))
        ;; Cap seized collateral to what is available
        (actual-seized (if (> seized-collateral current-collateral) current-collateral seized-collateral))
        (remaining-collateral (- current-collateral actual-seized))
        (remaining-minted (- current-minted repay-amount))
      )
        ;; Burn liquidator's synth tokens
        (burn-tokens tx-sender repay-amount)

        ;; Update or delete position
        (if (is-eq remaining-minted u0)
          (map-delete positions position-owner)
          (map-set positions position-owner {
            collateral: remaining-collateral,
            minted: remaining-minted,
            opened-at: (get opened-at position)
          })
        )

        ;; Transfer seized collateral to liquidator
        (try! (transfer-stx-out tx-sender actual-seized))

        (var-set total-collateral (- (var-get total-collateral) actual-seized))

        (print {
          event: "liquidation",
          liquidator: tx-sender,
          position-owner: position-owner,
          repaid: repay-amount,
          seized-collateral: actual-seized,
          bonus: bonus,
          block: stacks-block-height
        })
        (ok { seized: actual-seized, repaid: repay-amount })
      )
    )
  )
)

;; ============================================================
;; DELEGATED TRANSFER (ALLOWANCE)
;; ============================================================

;; Approve a spender to transfer up to amount tokens on behalf of caller
(define-public (approve (spender principal) (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (not (is-eq tx-sender spender)) ERR-SELF-TRANSFER)
    (map-set allowances { owner: tx-sender, spender: spender } amount)
    (print { event: "approve", owner: tx-sender, spender: spender, amount: amount })
    (ok true)
  )
)

;; Transfer tokens on behalf of owner (requires prior approval)
(define-public (transfer-from (amount uint) (owner principal) (recipient principal))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (not (is-eq owner recipient)) ERR-SELF-TRANSFER)

    (let ((allowed (default-to u0 (map-get? allowances { owner: owner, spender: tx-sender }))))
      (asserts! (>= allowed amount) ERR-NOT-AUTHORIZED)
      (asserts! (>= (get-balance-of owner) amount) ERR-INSUFFICIENT-BALANCE)

      (map-set allowances { owner: owner, spender: tx-sender } (- allowed amount))
      (map-set balances owner (- (get-balance-of owner) amount))
      (map-set balances recipient (+ (get-balance-of recipient) amount))

      (print { event: "transfer-from", from: owner, to: recipient, spender: tx-sender, amount: amount })
      (ok true)
    )
  )
)

;; Get current allowance
(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0 (map-get? allowances { owner: owner, spender: spender })))
)

;; ============================================================
;; READ-ONLY QUERIES
;; ============================================================

;; Get position details for a user
(define-read-only (get-position (user principal))
  (let ((position (map-get? positions user)))
    (match position
      pos
      (let (
        (price (var-get oracle-price))
        (ratio (compute-collateral-ratio (get collateral pos) (get minted pos) price))
      )
        (ok (some {
          collateral: (get collateral pos),
          minted: (get minted pos),
          opened-at: (get opened-at pos),
          collateral-ratio-bps: ratio,
          is-liquidatable: (< ratio LIQUIDATION-RATIO)
        }))
      )
      (ok none)
    )
  )
)

;; Get global protocol statistics
(define-read-only (get-protocol-stats)
  (ok {
    total-supply: (var-get total-supply),
    total-collateral: (var-get total-collateral),
    oracle-price: (var-get oracle-price),
    oracle-last-update: (var-get oracle-last-update),
    oracle-fresh: (is-oracle-fresh),
    accumulated-fees: (var-get accumulated-fees),
    paused: (var-get contract-paused)
  })
)

;; Calculate how much collateral is needed to mint a given amount of synths
(define-read-only (get-required-collateral (synth-amount uint))
  (let ((price (var-get oracle-price)))
    (if (is-eq price u0)
      ERR-ORACLE-NOT-SET
      ;; required = (synth-amount * price * MIN-COLLATERAL-RATIO) / (BPS-DENOMINATOR * PRECISION)
      (ok (/ (* (* synth-amount price) MIN-COLLATERAL-RATIO) (* BPS-DENOMINATOR PRECISION)))
    )
  )
)

;; Calculate max synths mintable for a given collateral amount
(define-read-only (get-max-mintable (collateral-amount uint))
  (let ((price (var-get oracle-price)))
    (if (is-eq price u0)
      ERR-ORACLE-NOT-SET
      ;; max = (collateral-amount * BPS-DENOMINATOR * PRECISION) / (price * MIN-COLLATERAL-RATIO)
      (ok (/ (* collateral-amount (* BPS-DENOMINATOR PRECISION)) (* price MIN-COLLATERAL-RATIO)))
    )
  )
)

;; Check if a given position is liquidatable
(define-read-only (is-liquidatable (user principal))
  (let ((position (map-get? positions user)))
    (match position
      pos
      (let (
        (price (var-get oracle-price))
        (ratio (compute-collateral-ratio (get collateral pos) (get minted pos) price))
      )
        (ok (< ratio LIQUIDATION-RATIO))
      )
      (ok false)
    )
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Pause or unpause the contract
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (var-set contract-paused paused)
    (print { event: "pause-updated", paused: paused })
    (ok true)
  )
)

;; Update the fee recipient address
(define-public (set-fee-recipient (new-recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (var-set fee-recipient new-recipient)
    (print { event: "fee-recipient-updated", recipient: new-recipient })
    (ok true)
  )
)

;; ============================================================
;; CONTRACT METADATA
;; ============================================================

(define-read-only (get-contract-info)
  (ok {
    name: "HadalX",
    symbol: "HDALX",
    description: "Synthetic asset for deep-ocean exploration sector exposure",
    decimals: u6,
    min-collateral-ratio-bps: MIN-COLLATERAL-RATIO,
    liquidation-ratio-bps: LIQUIDATION-RATIO,
    liquidation-penalty-bps: LIQUIDATION-PENALTY,
    protocol-fee-bps: PROTOCOL-FEE-BPS,
    max-supply: MAX-SUPPLY
  })
)
