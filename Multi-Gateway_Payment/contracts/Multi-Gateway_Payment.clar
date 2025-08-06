;; Multi-Gateway Payment Orchestration Platform
;; Smart Contract for Stacks Blockchain using Clarity

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_INVALID_GATEWAY (err u402))
(define-constant ERR_INSUFFICIENT_BALANCE (err u403))
(define-constant ERR_PAYMENT_FAILED (err u404))
(define-constant ERR_GATEWAY_NOT_ACTIVE (err u405))

;; Data Variables
(define-data-var total-transactions uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points
(define-data-var current-timestamp uint u0) ;; Manual timestamp counter

;; Payment Gateway Structure
(define-map payment-gateways
  { gateway-id: uint }
  {
    name: (string-ascii 50),
    fee-rate: uint,
    success-rate: uint,
    is-active: bool,
    total-volume: uint,
    total-transactions: uint
  }
)

;; Transaction Records
(define-map transactions
  { tx-id: uint }
  {
    sender: principal,
    recipient: principal,
    amount: uint,
    gateway-id: uint,
    status: (string-ascii 20),
    timestamp: uint,
    fee-charged: uint
  }
)

;; User Balances
(define-map user-balances
  { user: principal }
  { balance: uint }
)

;; Gateway Performance Metrics
(define-map gateway-metrics
  { gateway-id: uint, day: uint }
  {
    transactions: uint,
    volume: uint,
    failures: uint,
    avg-response-time: uint
  }
)

;; Initialize default gateways
(map-set payment-gateways
  { gateway-id: u1 }
  {
    name: "StripeGateway",
    fee-rate: u290, ;; 2.9%
    success-rate: u9950, ;; 99.5%
    is-active: true,
    total-volume: u0,
    total-transactions: u0
  }
)

(map-set payment-gateways
  { gateway-id: u2 }
  {
    name: "PayPalGateway", 
    fee-rate: u320, ;; 3.2%
    success-rate: u9920, ;; 99.2%
    is-active: true,
    total-volume: u0,
    total-transactions: u0
  }
)

(map-set payment-gateways
  { gateway-id: u3 }
  {
    name: "SquareGateway",
    fee-rate: u275, ;; 2.75%
    success-rate: u9960, ;; 99.6%
    is-active: true,
    total-volume: u0,
    total-transactions: u0
  }
)

;; Helper Functions

;; Increment timestamp counter
(define-private (increment-timestamp)
  (let ((current-time (var-get current-timestamp)))
    (var-set current-timestamp (+ current-time u1))
    (+ current-time u1))
)

;; Get optimal gateway based on amount and success rate
(define-read-only (get-optimal-gateway (amount uint))
  (let (
    (gateway1 (unwrap! (map-get? payment-gateways { gateway-id: u1 }) u0))
    (gateway2 (unwrap! (map-get? payment-gateways { gateway-id: u2 }) u0))
    (gateway3 (unwrap! (map-get? payment-gateways { gateway-id: u3 }) u0))
  )
  ;; Simple algorithm: prefer lowest fees for small amounts, highest success rate for large amounts
  (if (< amount u1000000) ;; Less than 10,000 units
    ;; Choose gateway with lowest fee
    (if (and (< (get fee-rate gateway1) (get fee-rate gateway2))
             (< (get fee-rate gateway1) (get fee-rate gateway3))
             (get is-active gateway1))
      u1
      (if (and (< (get fee-rate gateway2) (get fee-rate gateway3))
               (get is-active gateway2))
        u2
        u3))
    ;; Choose gateway with highest success rate
    (if (and (> (get success-rate gateway1) (get success-rate gateway2))
             (> (get success-rate gateway1) (get success-rate gateway3))
             (get is-active gateway1))
      u1
      (if (and (> (get success-rate gateway2) (get success-rate gateway3))
               (get is-active gateway2))
        u2
        u3))))
)

;; Calculate total fee including gateway and platform fees
(define-read-only (calculate-total-fee (amount uint) (gateway-id uint))
  (let (
    (gateway (unwrap! (map-get? payment-gateways { gateway-id: gateway-id }) u0))
    (gateway-fee (/ (* amount (get fee-rate gateway)) u10000))
    (platform-fee (/ (* amount (var-get platform-fee-rate)) u10000))
  )
  (+ gateway-fee platform-fee))
)

;; Public Functions

;; Add funds to user balance
(define-public (deposit (amount uint))
  (let (
    (current-balance (default-to u0 (get balance (map-get? user-balances { user: tx-sender }))))
  )
  (map-set user-balances
    { user: tx-sender }
    { balance: (+ current-balance amount) })
  (ok amount))
)

;; Process payment with automatic gateway selection
(define-public (process-payment (recipient principal) (amount uint))
  (let (
    (optimal-gateway (get-optimal-gateway amount))
    (total-fee (calculate-total-fee amount optimal-gateway))
    (sender-balance (default-to u0 (get balance (map-get? user-balances { user: tx-sender }))))
    (total-required (+ amount total-fee))
    (tx-id (+ (var-get total-transactions) u1))
  )
  
  ;; Check sufficient balance
  (asserts! (>= sender-balance total-required) ERR_INSUFFICIENT_BALANCE)
  
  ;; Verify gateway is active
  (let ((gateway (unwrap! (map-get? payment-gateways { gateway-id: optimal-gateway }) ERR_INVALID_GATEWAY)))
    (asserts! (get is-active gateway) ERR_GATEWAY_NOT_ACTIVE)
    
    ;; Update sender balance
    (map-set user-balances
      { user: tx-sender }
      { balance: (- sender-balance total-required) })
    
    ;; Update recipient balance
    (let ((recipient-balance (default-to u0 (get balance (map-get? user-balances { user: recipient })))))
      (map-set user-balances
        { user: recipient }
        { balance: (+ recipient-balance amount) }))
    
    ;; Record transaction
    (map-set transactions
      { tx-id: tx-id }
      {
        sender: tx-sender,
        recipient: recipient,
        amount: amount,
        gateway-id: optimal-gateway,
        status: "completed",
        timestamp: (increment-timestamp),
        fee-charged: total-fee
      })
    
    ;; Update gateway statistics
    (map-set payment-gateways
      { gateway-id: optimal-gateway }
      {
        name: (get name gateway),
        fee-rate: (get fee-rate gateway),
        success-rate: (get success-rate gateway),
        is-active: (get is-active gateway),
        total-volume: (+ (get total-volume gateway) amount),
        total-transactions: (+ (get total-transactions gateway) u1)
      })
    
    ;; Update total transactions counter
    (var-set total-transactions tx-id)
    
    (ok tx-id))))

;; Process payment with specific gateway
(define-public (process-payment-with-gateway (recipient principal) (amount uint) (gateway-id uint))
  (let (
    (total-fee (calculate-total-fee amount gateway-id))
    (sender-balance (default-to u0 (get balance (map-get? user-balances { user: tx-sender }))))
    (total-required (+ amount total-fee))
    (tx-id (+ (var-get total-transactions) u1))
  )
  
  ;; Check sufficient balance
  (asserts! (>= sender-balance total-required) ERR_INSUFFICIENT_BALANCE)
  
  ;; Verify gateway exists and is active
  (let ((gateway (unwrap! (map-get? payment-gateways { gateway-id: gateway-id }) ERR_INVALID_GATEWAY)))
    (asserts! (get is-active gateway) ERR_GATEWAY_NOT_ACTIVE)
    
    ;; Update balances and record transaction (same as above)
    (map-set user-balances
      { user: tx-sender }
      { balance: (- sender-balance total-required) })
    
    (let ((recipient-balance (default-to u0 (get balance (map-get? user-balances { user: recipient })))))
      (map-set user-balances
        { user: recipient }
        { balance: (+ recipient-balance amount) }))
    
    (map-set transactions
      { tx-id: tx-id }
      {
        sender: tx-sender,
        recipient: recipient,
        amount: amount,
        gateway-id: gateway-id,
        status: "completed",
        timestamp: (increment-timestamp),
        fee-charged: total-fee
      })
    
    (var-set total-transactions tx-id)
    (ok tx-id)))
)

;; Admin Functions (only contract owner)

;; Add new payment gateway
(define-public (add-gateway (gateway-id uint) (name (string-ascii 50)) (fee-rate uint) (success-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (map-set payment-gateways
      { gateway-id: gateway-id }
      {
        name: name,
        fee-rate: fee-rate,
        success-rate: success-rate,
        is-active: true,
        total-volume: u0,
        total-transactions: u0
      })
    (ok gateway-id))
)

;; Toggle gateway status
(define-public (toggle-gateway (gateway-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (let ((gateway (unwrap! (map-get? payment-gateways { gateway-id: gateway-id }) ERR_INVALID_GATEWAY)))
      (map-set payment-gateways
        { gateway-id: gateway-id }
        {
          name: (get name gateway),
          fee-rate: (get fee-rate gateway),
          success-rate: (get success-rate gateway),
          is-active: (not (get is-active gateway)),
          total-volume: (get total-volume gateway),
          total-transactions: (get total-transactions gateway)
        })
      (ok (not (get is-active gateway)))))
)

;; Update platform fee rate
(define-public (update-platform-fee (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set platform-fee-rate new-rate)
    (ok new-rate))
)

;; Set external timestamp (for integration with external systems)
(define-public (set-timestamp (timestamp uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set current-timestamp timestamp)
    (ok timestamp))
)

;; Read-only functions

;; Get current timestamp
(define-read-only (get-current-timestamp)
  (var-get current-timestamp)
)

;; Get user balance
(define-read-only (get-balance (user principal))
  (default-to u0 (get balance (map-get? user-balances { user: user })))
)

;; Get gateway information
(define-read-only (get-gateway-info (gateway-id uint))
  (map-get? payment-gateways { gateway-id: gateway-id })
)

;; Get transaction details
(define-read-only (get-transaction (tx-id uint))
  (map-get? transactions { tx-id: tx-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-transactions: (var-get total-transactions),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)