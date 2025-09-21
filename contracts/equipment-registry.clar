;; Equipment Registry Contract
;; Manages equipment tokenization, registration, verification, and ownership tracking
;; Handles equipment metadata, condition monitoring, and maintenance records

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_EQUIPMENT_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_REGISTERED (err u102))
(define-constant ERR_INVALID_PARAMETERS (err u103))
(define-constant ERR_NOT_OWNER (err u104))
(define-constant ERR_EQUIPMENT_IN_USE (err u105))
(define-constant ERR_INVALID_CONDITION (err u106))

;; Equipment Status Constants
(define-constant STATUS_AVAILABLE u0)
(define-constant STATUS_LEASED u1)
(define-constant STATUS_MAINTENANCE u2)
(define-constant STATUS_RETIRED u3)

;; Equipment Type Constants
(define-constant TYPE_TRACTOR u1)
(define-constant TYPE_HARVESTER u2)
(define-constant TYPE_PLANTER u3)
(define-constant TYPE_CULTIVATOR u4)
(define-constant TYPE_SPRAYER u5)

;; Condition Rating Constants
(define-constant CONDITION_EXCELLENT u5)
(define-constant CONDITION_GOOD u4)
(define-constant CONDITION_FAIR u3)
(define-constant CONDITION_POOR u2)
(define-constant CONDITION_NEEDS_REPAIR u1)

;; Data Variables
(define-data-var next-equipment-id uint u1)
(define-data-var total-equipment-registered uint u0)
(define-data-var contract-admin principal tx-sender)

;; Equipment Registry Data Map
(define-map equipment-registry
  { equipment-id: uint }
  {
    owner: principal,
    equipment-type: uint,
    brand: (string-ascii 64),
    model: (string-ascii 64),
    year: uint,
    serial-number: (string-ascii 128),
    condition-rating: uint,
    hourly-rate: uint,
    daily-rate: uint,
    status: uint,
    location: (string-ascii 128),
    description: (string-ascii 256),
    created-at: uint,
    last-updated: uint
  }
)

;; Equipment Ownership History
(define-map ownership-history
  { equipment-id: uint, record-id: uint }
  {
    previous-owner: principal,
    new-owner: principal,
    transfer-date: uint,
    transfer-reason: (string-ascii 128)
  }
)

;; Maintenance Records
(define-map maintenance-records
  { equipment-id: uint, maintenance-id: uint }
  {
    maintenance-type: (string-ascii 64),
    description: (string-ascii 256),
    cost: uint,
    performed-by: principal,
    date-performed: uint,
    next-service-due: uint
  }
)

;; Equipment Verification Status
(define-map equipment-verification
  { equipment-id: uint }
  {
    verified: bool,
    verified-by: principal,
    verification-date: uint,
    verification-notes: (string-ascii 256)
  }
)

;; Equipment Usage Statistics
(define-map equipment-usage
  { equipment-id: uint }
  {
    total-hours: uint,
    total-leases: uint,
    total-revenue: uint,
    last-lease-end: uint,
    average-rating: uint
  }
)

;; Track next maintenance and ownership record IDs
(define-map equipment-counters
  { equipment-id: uint }
  {
    next-maintenance-id: uint,
    next-ownership-record: uint
  }
)

;; Private Functions

;; Validate equipment parameters
(define-private (validate-equipment-params (equipment-type uint) (condition-rating uint) (hourly-rate uint) (daily-rate uint))
  (and
    (and (>= equipment-type TYPE_TRACTOR) (<= equipment-type TYPE_SPRAYER))
    (and (>= condition-rating CONDITION_NEEDS_REPAIR) (<= condition-rating CONDITION_EXCELLENT))
    (> hourly-rate u0)
    (> daily-rate u0)
  )
)

;; Initialize equipment counters
(define-private (init-equipment-counters (equipment-id uint))
  (map-set equipment-counters
    { equipment-id: equipment-id }
    {
      next-maintenance-id: u1,
      next-ownership-record: u1
    }
  )
)

;; Public Functions

;; Register new equipment
(define-public (register-equipment 
  (equipment-type uint)
  (brand (string-ascii 64))
  (model (string-ascii 64))
  (year uint)
  (serial-number (string-ascii 128))
  (condition-rating uint)
  (hourly-rate uint)
  (daily-rate uint)
  (location (string-ascii 128))
  (description (string-ascii 256)))
  (let (
    (equipment-id (var-get next-equipment-id))
    (owner tx-sender)
  )
    (asserts! (validate-equipment-params equipment-type condition-rating hourly-rate daily-rate) ERR_INVALID_PARAMETERS)
    (asserts! (> (len brand) u0) ERR_INVALID_PARAMETERS)
    (asserts! (> (len model) u0) ERR_INVALID_PARAMETERS)
    (asserts! (> (len serial-number) u0) ERR_INVALID_PARAMETERS)
    (asserts! (> year u1900) ERR_INVALID_PARAMETERS)
    
    ;; Register equipment
    (map-set equipment-registry
      { equipment-id: equipment-id }
      {
        owner: owner,
        equipment-type: equipment-type,
        brand: brand,
        model: model,
        year: year,
        serial-number: serial-number,
        condition-rating: condition-rating,
        hourly-rate: hourly-rate,
        daily-rate: daily-rate,
        status: STATUS_AVAILABLE,
        location: location,
        description: description,
        created-at: stacks-block-height,
        last-updated: stacks-block-height
      }
    )
    
    ;; Initialize usage statistics
    (map-set equipment-usage
      { equipment-id: equipment-id }
      {
        total-hours: u0,
        total-leases: u0,
        total-revenue: u0,
        last-lease-end: u0,
        average-rating: u0
      }
    )
    
    ;; Initialize counters
    (init-equipment-counters equipment-id)
    
    ;; Update contract state
    (var-set next-equipment-id (+ equipment-id u1))
    (var-set total-equipment-registered (+ (var-get total-equipment-registered) u1))
    
    (ok equipment-id)
  )
)

;; Update equipment status
(define-public (update-equipment-status (equipment-id uint) (new-status uint))
  (let (
    (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
  )
    (asserts! (is-eq (get owner equipment) tx-sender) ERR_NOT_OWNER)
    (asserts! (<= new-status STATUS_RETIRED) ERR_INVALID_PARAMETERS)
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment {
        status: new-status,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Update equipment rates
(define-public (update-equipment-rates (equipment-id uint) (hourly-rate uint) (daily-rate uint))
  (let (
    (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
  )
    (asserts! (is-eq (get owner equipment) tx-sender) ERR_NOT_OWNER)
    (asserts! (> hourly-rate u0) ERR_INVALID_PARAMETERS)
    (asserts! (> daily-rate u0) ERR_INVALID_PARAMETERS)
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment {
        hourly-rate: hourly-rate,
        daily-rate: daily-rate,
        last-updated: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Add maintenance record
(define-public (add-maintenance-record 
  (equipment-id uint)
  (maintenance-type (string-ascii 64))
  (description (string-ascii 256))
  (cost uint)
  (next-service-due uint))
  (let (
    (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    (counters (unwrap! (map-get? equipment-counters { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    (maintenance-id (get next-maintenance-id counters))
  )
    (asserts! (is-eq (get owner equipment) tx-sender) ERR_NOT_OWNER)
    (asserts! (> (len maintenance-type) u0) ERR_INVALID_PARAMETERS)
    
    ;; Add maintenance record
    (map-set maintenance-records
      { equipment-id: equipment-id, maintenance-id: maintenance-id }
      {
        maintenance-type: maintenance-type,
        description: description,
        cost: cost,
        performed-by: tx-sender,
        date-performed: stacks-block-height,
        next-service-due: next-service-due
      }
    )
    
    ;; Update counters
    (map-set equipment-counters
      { equipment-id: equipment-id }
      (merge counters {
        next-maintenance-id: (+ maintenance-id u1)
      })
    )
    
    (ok maintenance-id)
  )
)

;; Transfer equipment ownership
(define-public (transfer-equipment (equipment-id uint) (new-owner principal) (transfer-reason (string-ascii 128)))
  (let (
    (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    (counters (unwrap! (map-get? equipment-counters { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    (ownership-record-id (get next-ownership-record counters))
  )
    (asserts! (is-eq (get owner equipment) tx-sender) ERR_NOT_OWNER)
    (asserts! (is-eq (get status equipment) STATUS_AVAILABLE) ERR_EQUIPMENT_IN_USE)
    
    ;; Record ownership transfer
    (map-set ownership-history
      { equipment-id: equipment-id, record-id: ownership-record-id }
      {
        previous-owner: tx-sender,
        new-owner: new-owner,
        transfer-date: stacks-block-height,
        transfer-reason: transfer-reason
      }
    )
    
    ;; Update equipment ownership
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment {
        owner: new-owner,
        last-updated: stacks-block-height
      })
    )
    
    ;; Update counters
    (map-set equipment-counters
      { equipment-id: equipment-id }
      (merge counters {
        next-ownership-record: (+ ownership-record-id u1)
      })
    )
    
    (ok true)
  )
)

;; Verify equipment (admin only)
(define-public (verify-equipment (equipment-id uint) (verification-notes (string-ascii 256)))
  (let (
    (equipment (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR_UNAUTHORIZED)
    
    (map-set equipment-verification
      { equipment-id: equipment-id }
      {
        verified: true,
        verified-by: tx-sender,
        verification-date: stacks-block-height,
        verification-notes: verification-notes
      }
    )
    (ok true)
  )
)

;; Read-only functions

;; Get equipment details
(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment-registry { equipment-id: equipment-id })
)

;; Get equipment usage statistics
(define-read-only (get-equipment-usage (equipment-id uint))
  (map-get? equipment-usage { equipment-id: equipment-id })
)

;; Get maintenance record
(define-read-only (get-maintenance-record (equipment-id uint) (maintenance-id uint))
  (map-get? maintenance-records { equipment-id: equipment-id, maintenance-id: maintenance-id })
)

;; Get ownership history record
(define-read-only (get-ownership-record (equipment-id uint) (record-id uint))
  (map-get? ownership-history { equipment-id: equipment-id, record-id: record-id })
)

;; Get equipment verification status
(define-read-only (get-verification-status (equipment-id uint))
  (map-get? equipment-verification { equipment-id: equipment-id })
)

;; Check if equipment is available for lease
(define-read-only (is-equipment-available (equipment-id uint))
  (match (map-get? equipment-registry { equipment-id: equipment-id })
    equipment (is-eq (get status equipment) STATUS_AVAILABLE)
    false
  )
)

;; Get contract statistics
(define-read-only (get-contract-stats)
  {
    total-equipment: (var-get total-equipment-registered),
    next-equipment-id: (var-get next-equipment-id),
    contract-admin: (var-get contract-admin)
  }
)
