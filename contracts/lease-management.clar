;; Lease Management Contract
;; Processes lease applications, manages lease terms, payment schedules, and security deposits
;; Handles automated lease renewals, terminations, and farmer credit scoring

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_LEASE_NOT_FOUND (err u201))
(define-constant ERR_INVALID_PARAMETERS (err u202))
(define-constant ERR_INSUFFICIENT_DEPOSIT (err u203))
(define-constant ERR_EQUIPMENT_NOT_AVAILABLE (err u204))
(define-constant ERR_LEASE_ALREADY_ACTIVE (err u205))
(define-constant ERR_PAYMENT_OVERDUE (err u206))
(define-constant ERR_LEASE_TERMINATED (err u207))
(define-constant ERR_FARMER_NOT_FOUND (err u208))
(define-constant ERR_INSUFFICIENT_CREDIT (err u209))

;; Lease Status Constants
(define-constant LEASE_STATUS_PENDING u0)
(define-constant LEASE_STATUS_ACTIVE u1)
(define-constant LEASE_STATUS_COMPLETED u2)
(define-constant LEASE_STATUS_TERMINATED u3)
(define-constant LEASE_STATUS_OVERDUE u4)

;; Payment Status Constants
(define-constant PAYMENT_STATUS_PENDING u0)
(define-constant PAYMENT_STATUS_PAID u1)
(define-constant PAYMENT_STATUS_OVERDUE u2)
(define-constant PAYMENT_STATUS_PARTIAL u3)

;; Credit Rating Constants
(define-constant CREDIT_EXCELLENT u5)
(define-constant CREDIT_GOOD u4)
(define-constant CREDIT_FAIR u3)
(define-constant CREDIT_POOR u2)
(define-constant CREDIT_VERY_POOR u1)

;; Minimum credit score for lease approval
(define-constant MIN_CREDIT_SCORE u3)

;; Data Variables
(define-data-var next-lease-id uint u1)
(define-data-var total-leases-created uint u0)
(define-data-var total-active-leases uint u0)
(define-data-var contract-admin principal tx-sender)

;; Farmer Registration and Credit Tracking
(define-map farmer-profiles
  { farmer: principal }
  {
    name: (string-ascii 128),
    farm-location: (string-ascii 128),
    credit-score: uint,
    total-leases: uint,
    successful-leases: uint,
    total-payments-made: uint,
    total-amount-paid: uint,
    last-lease-date: uint,
    registration-date: uint,
    is-verified: bool
  }
)

;; Lease Agreements
(define-map lease-agreements
  { lease-id: uint }
  {
    equipment-id: uint,
    farmer: principal,
    owner: principal,
    start-date: uint,
    end-date: uint,
    daily-rate: uint,
    total-cost: uint,
    security-deposit: uint,
    deposit-paid: uint,
    status: uint,
    created-at: uint,
    last-payment-date: uint,
    total-paid: uint,
    penalty-amount: uint
  }
)

;; Payment Schedule
(define-map payment-schedule
  { lease-id: uint, payment-id: uint }
  {
    amount-due: uint,
    due-date: uint,
    amount-paid: uint,
    payment-date: uint,
    status: uint,
    late-fee: uint
  }
)

;; Lease Applications
(define-map lease-applications
  { application-id: uint }
  {
    equipment-id: uint,
    farmer: principal,
    requested-start-date: uint,
    requested-duration: uint,
    purpose: (string-ascii 256),
    application-date: uint,
    status: uint,
    reviewed-by: (optional principal),
    review-notes: (string-ascii 256)
  }
)

;; Security Deposits Tracking
(define-map security-deposits
  { lease-id: uint }
  {
    amount: uint,
    paid-date: uint,
    refund-amount: uint,
    refund-date: (optional uint),
    deductions: uint,
    deduction-reasons: (string-ascii 256)
  }
)

;; Track payment and application counters
(define-map lease-counters
  { lease-id: uint }
  {
    next-payment-id: uint
  }
)

(define-data-var next-application-id uint u1)

;; Private Functions

;; Calculate security deposit (20% of total lease cost)
(define-private (calculate-security-deposit (total-cost uint))
  (/ (* total-cost u20) u100)
)

;; Calculate total lease cost
(define-private (calculate-total-cost (daily-rate uint) (duration-days uint))
  (* daily-rate duration-days)
)

;; Validate lease parameters
(define-private (validate-lease-params (equipment-id uint) (duration-days uint))
  (and
    (> equipment-id u0)
    (and (>= duration-days u1) (<= duration-days u365)) ;; 1 day to 1 year max
  )
)

;; Initialize lease counters
(define-private (init-lease-counters (lease-id uint))
  (map-set lease-counters
    { lease-id: lease-id }
    {
      next-payment-id: u1
    }
  )
)

;; Update farmer credit score based on payment history
(define-private (update-farmer-credit-score (farmer principal) (payment-on-time bool))
  (match (map-get? farmer-profiles { farmer: farmer })
    profile
    (let (
      (current-score (get credit-score profile))
      (new-score (if payment-on-time 
                     (if (< current-score CREDIT_EXCELLENT) (+ current-score u1) current-score)
                     (if (> current-score CREDIT_VERY_POOR) (- current-score u1) current-score)))
    )
      (map-set farmer-profiles
        { farmer: farmer }
        (merge profile {
          credit-score: new-score,
          total-payments-made: (+ (get total-payments-made profile) u1)
        })
      )
      true
    )
    false
  )
)

;; Public Functions

;; Register farmer profile
(define-public (register-farmer (name (string-ascii 128)) (farm-location (string-ascii 128)))
  (let (
    (farmer tx-sender)
  )
    (asserts! (is-none (map-get? farmer-profiles { farmer: farmer })) ERR_LEASE_ALREADY_ACTIVE)
    (asserts! (> (len name) u0) ERR_INVALID_PARAMETERS)
    (asserts! (> (len farm-location) u0) ERR_INVALID_PARAMETERS)
    
    (map-set farmer-profiles
      { farmer: farmer }
      {
        name: name,
        farm-location: farm-location,
        credit-score: CREDIT_FAIR, ;; Default credit score
        total-leases: u0,
        successful-leases: u0,
        total-payments-made: u0,
        total-amount-paid: u0,
        last-lease-date: u0,
        registration-date: stacks-block-height,
        is-verified: false
      }
    )
    (ok true)
  )
)

;; Submit lease application
(define-public (submit-lease-application 
  (equipment-id uint)
  (requested-start-date uint)
  (requested-duration uint)
  (purpose (string-ascii 256)))
  (let (
    (application-id (var-get next-application-id))
    (farmer tx-sender)
    (farmer-profile (unwrap! (map-get? farmer-profiles { farmer: farmer }) ERR_FARMER_NOT_FOUND))
  )
    (asserts! (validate-lease-params equipment-id requested-duration) ERR_INVALID_PARAMETERS)
    (asserts! (>= (get credit-score farmer-profile) MIN_CREDIT_SCORE) ERR_INSUFFICIENT_CREDIT)
    (asserts! (> (len purpose) u0) ERR_INVALID_PARAMETERS)
    (asserts! (>= requested-start-date stacks-block-height) ERR_INVALID_PARAMETERS)
    
    (map-set lease-applications
      { application-id: application-id }
      {
        equipment-id: equipment-id,
        farmer: farmer,
        requested-start-date: requested-start-date,
        requested-duration: requested-duration,
        purpose: purpose,
        application-date: stacks-block-height,
        status: LEASE_STATUS_PENDING,
        reviewed-by: none,
        review-notes: ""
      }
    )
    
    (var-set next-application-id (+ application-id u1))
    (ok application-id)
  )
)

;; Create lease agreement (owner approval)
(define-public (create-lease-agreement 
  (application-id uint)
  (daily-rate uint)
  (approved bool))
  (let (
    (application (unwrap! (map-get? lease-applications { application-id: application-id }) ERR_LEASE_NOT_FOUND))
    (equipment-id (get equipment-id application))
    (farmer (get farmer application))
    (duration (get requested-duration application))
    (start-date (get requested-start-date application))
    (lease-id (var-get next-lease-id))
    (total-cost (calculate-total-cost daily-rate duration))
    (security-deposit (calculate-security-deposit total-cost))
  )
    (asserts! (> daily-rate u0) ERR_INVALID_PARAMETERS)
    
    (if approved
      (begin
        ;; Create lease agreement
        (map-set lease-agreements
          { lease-id: lease-id }
          {
            equipment-id: equipment-id,
            farmer: farmer,
            owner: tx-sender,
            start-date: start-date,
            end-date: (+ start-date duration),
            daily-rate: daily-rate,
            total-cost: total-cost,
            security-deposit: security-deposit,
            deposit-paid: u0,
            status: LEASE_STATUS_PENDING,
            created-at: stacks-block-height,
            last-payment-date: u0,
            total-paid: u0,
            penalty-amount: u0
          }
        )
        
        ;; Initialize security deposit tracking
        (map-set security-deposits
          { lease-id: lease-id }
          {
            amount: security-deposit,
            paid-date: u0,
            refund-amount: security-deposit,
            refund-date: none,
            deductions: u0,
            deduction-reasons: ""
          }
        )
        
        ;; Initialize lease counters
        (init-lease-counters lease-id)
        
        ;; Update application status
        (map-set lease-applications
          { application-id: application-id }
          (merge application {
            status: LEASE_STATUS_ACTIVE,
            reviewed-by: (some tx-sender),
            review-notes: "Application approved"
          })
        )
        
        ;; Update contract state
        (var-set next-lease-id (+ lease-id u1))
        (var-set total-leases-created (+ (var-get total-leases-created) u1))
        
        (ok lease-id)
      )
      (begin
        ;; Reject application
        (map-set lease-applications
          { application-id: application-id }
          (merge application {
            status: LEASE_STATUS_TERMINATED,
            reviewed-by: (some tx-sender),
            review-notes: "Application rejected"
          })
        )
        (ok u0)
      )
    )
  )
)

;; Pay security deposit
(define-public (pay-security-deposit (lease-id uint))
  (let (
    (lease (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
    (deposit-info (unwrap! (map-get? security-deposits { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
    (deposit-amount (get security-deposit lease))
  )
    (asserts! (is-eq (get farmer lease) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get deposit-paid lease) u0) ERR_LEASE_ALREADY_ACTIVE)
    
    ;; Transfer security deposit (in a real implementation, this would handle STX transfer)
    ;; For this demo, we'll just update the record
    
    ;; Update lease agreement
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease {
        deposit-paid: deposit-amount,
        status: LEASE_STATUS_ACTIVE
      })
    )
    
    ;; Update security deposit tracking
    (map-set security-deposits
      { lease-id: lease-id }
      (merge deposit-info {
        paid-date: stacks-block-height
      })
    )
    
    ;; Update active lease count
    (var-set total-active-leases (+ (var-get total-active-leases) u1))
    
    (ok true)
  )
)

;; Make lease payment
(define-public (make-payment (lease-id uint) (amount uint))
  (let (
    (lease (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
    (farmer (get farmer lease))
  )
    (asserts! (is-eq farmer tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status lease) LEASE_STATUS_ACTIVE) ERR_LEASE_TERMINATED)
    (asserts! (> amount u0) ERR_INVALID_PARAMETERS)
    
    ;; Update lease payment information
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease {
        last-payment-date: stacks-block-height,
        total-paid: (+ (get total-paid lease) amount)
      })
    )
    
    ;; Update farmer payment history
    (match (map-get? farmer-profiles { farmer: farmer })
      profile (map-set farmer-profiles
        { farmer: farmer }
        (merge profile {
          total-amount-paid: (+ (get total-amount-paid profile) amount)
        })
      )
      false
    )
    
    ;; Update credit score (assuming payment is on time)
    (update-farmer-credit-score farmer true)
    
    (ok true)
  )
)

;; Complete lease
(define-public (complete-lease (lease-id uint))
  (let (
    (lease (unwrap! (map-get? lease-agreements { lease-id: lease-id }) ERR_LEASE_NOT_FOUND))
    (farmer (get farmer lease))
  )
    (asserts! (or (is-eq (get farmer lease) tx-sender) (is-eq (get owner lease) tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status lease) LEASE_STATUS_ACTIVE) ERR_LEASE_TERMINATED)
    (asserts! (>= stacks-block-height (get end-date lease)) ERR_INVALID_PARAMETERS)
    
    ;; Update lease status
    (map-set lease-agreements
      { lease-id: lease-id }
      (merge lease {
        status: LEASE_STATUS_COMPLETED
      })
    )
    
    ;; Update farmer profile
    (match (map-get? farmer-profiles { farmer: farmer })
      profile (map-set farmer-profiles
        { farmer: farmer }
        (merge profile {
          successful-leases: (+ (get successful-leases profile) u1),
          last-lease-date: stacks-block-height
        })
      )
      false
    )
    
    ;; Update active lease count
    (var-set total-active-leases (- (var-get total-active-leases) u1))
    
    (ok true)
  )
)

;; Read-only functions

;; Get lease details
(define-read-only (get-lease (lease-id uint))
  (map-get? lease-agreements { lease-id: lease-id })
)

;; Get farmer profile
(define-read-only (get-farmer-profile (farmer principal))
  (map-get? farmer-profiles { farmer: farmer })
)

;; Get lease application
(define-read-only (get-lease-application (application-id uint))
  (map-get? lease-applications { application-id: application-id })
)

;; Get security deposit info
(define-read-only (get-security-deposit (lease-id uint))
  (map-get? security-deposits { lease-id: lease-id })
)

;; Check if farmer is eligible for lease
(define-read-only (is-farmer-eligible (farmer principal))
  (match (map-get? farmer-profiles { farmer: farmer })
    profile (>= (get credit-score profile) MIN_CREDIT_SCORE)
    false
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-leases: (var-get total-leases-created),
    active-leases: (var-get total-active-leases),
    next-lease-id: (var-get next-lease-id),
    next-application-id: (var-get next-application-id)
  }
)
