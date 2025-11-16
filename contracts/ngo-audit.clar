;; NGO Audit System Contract
;; Transparent financial reporting and auditing for non-governmental organizations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-ngo-inactive (err u105))
(define-constant err-not-auditor (err u106))
(define-constant err-already-verified (err u107))
(define-constant err-invalid-status (err u108))
(define-constant err-insufficient-balance (err u109))
(define-constant err-invalid-period (err u110))

;; Data Variables
(define-data-var ngo-count uint u0)
(define-data-var transaction-count uint u0)
(define-data-var report-count uint u0)
(define-data-var audit-count uint u0)

;; Data Maps
(define-map ngos
  principal
  {
    name: (string-ascii 100),
    registration-number: (string-ascii 50),
    admin: principal,
    total-donations: uint,
    total-expenditures: uint,
    current-balance: uint,
    status: (string-ascii 20),
    compliance-score: uint,
    registered-at: uint,
    last-audit-date: uint
  }
)

(define-map auditors
  principal
  {
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    active: bool,
    assigned-ngos: uint,
    audits-completed: uint,
    registered-at: uint
  }
)

(define-map donations
  uint
  {
    ngo: principal,
    donor: principal,
    amount: uint,
    currency: (string-ascii 10),
    purpose: (string-ascii 200),
    timestamp: uint,
    fiscal-year: uint,
    quarter: uint
  }
)

(define-map expenditures
  uint
  {
    ngo: principal,
    amount: uint,
    category: (string-ascii 50),
    description: (string-ascii 200),
    recipient: (string-ascii 100),
    approved-by: principal,
    timestamp: uint,
    fiscal-year: uint,
    quarter: uint,
    verified: bool
  }
)

(define-map quarterly-reports
  uint
  {
    ngo: principal,
    fiscal-year: uint,
    quarter: uint,
    opening-balance: uint,
    total-donations: uint,
    total-expenditures: uint,
    closing-balance: uint,
    document-hash: (string-ascii 64),
    submitted-at: uint,
    submitted-by: principal,
    verified: bool,
    verified-by: (optional principal),
    verified-at: (optional uint)
  }
)

(define-map audit-opinions
  uint
  {
    ngo: principal,
    auditor: principal,
    fiscal-year: uint,
    opinion-type: (string-ascii 50),
    findings: (string-ascii 500),
    recommendations: (string-ascii 500),
    compliance-score: uint,
    audit-date: uint
  }
)

(define-map ngo-auditor-assignments
  { ngo: principal, auditor: principal }
  {
    assigned-at: uint,
    active: bool
  }
)

(define-map discrepancy-flags
  uint
  {
    ngo: principal,
    transaction-id: uint,
    transaction-type: (string-ascii 20),
    flagged-by: principal,
    reason: (string-ascii 300),
    flagged-at: uint,
    resolved: bool
  }
)

;; Private Functions
(define-private (is-ngo-admin (ngo principal))
  (match (map-get? ngos ngo)
    ngo-data (is-eq tx-sender (get admin ngo-data))
    false
  )
)

(define-private (is-ngo-active (ngo principal))
  (match (map-get? ngos ngo)
    ngo-data (is-eq (get status ngo-data) "active")
    false
  )
)

(define-private (is-authorized-auditor (auditor principal))
  (match (map-get? auditors auditor)
    auditor-data (get active auditor-data)
    false
  )
)

(define-private (is-assigned-auditor (ngo principal) (auditor principal))
  (match (map-get? ngo-auditor-assignments { ngo: ngo, auditor: auditor })
    assignment (get active assignment)
    false
  )
)

;; Public Functions

;; Register a new NGO
(define-public (register-ngo (name (string-ascii 100)) (registration-number (string-ascii 50)))
  (let
    (
      (ngo-principal tx-sender)
    )
    (asserts! (is-none (map-get? ngos ngo-principal)) err-already-exists)
    (map-set ngos ngo-principal {
      name: name,
      registration-number: registration-number,
      admin: tx-sender,
      total-donations: u0,
      total-expenditures: u0,
      current-balance: u0,
      status: "active",
      compliance-score: u100,
      registered-at: stacks-block-height,
      last-audit-date: u0
    })
    (var-set ngo-count (+ (var-get ngo-count) u1))
    (ok true)
  )
)

;; Register an auditor
(define-public (register-auditor (auditor principal) (name (string-ascii 100)) (license-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? auditors auditor)) err-already-exists)
    (map-set auditors auditor {
      name: name,
      license-number: license-number,
      active: true,
      assigned-ngos: u0,
      audits-completed: u0,
      registered-at: stacks-block-height
    })
    (ok true)
  )
)

;; Assign auditor to NGO
(define-public (assign-auditor (ngo principal) (auditor principal))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-ngo-admin ngo)) err-unauthorized)
    (asserts! (is-some (map-get? ngos ngo)) err-not-found)
    (asserts! (is-authorized-auditor auditor) err-not-auditor)
    (map-set ngo-auditor-assignments { ngo: ngo, auditor: auditor } {
      assigned-at: stacks-block-height,
      active: true
    })
    (match (map-get? auditors auditor)
      auditor-data
        (map-set auditors auditor (merge auditor-data { assigned-ngos: (+ (get assigned-ngos auditor-data) u1) }))
      false
    )
    (ok true)
  )
)

;; Record a donation
(define-public (record-donation 
    (ngo principal) 
    (amount uint) 
    (currency (string-ascii 10)) 
    (purpose (string-ascii 200))
    (fiscal-year uint)
    (quarter uint)
  )
  (let
    (
      (transaction-id (var-get transaction-count))
    )
    (asserts! (is-ngo-admin ngo) err-unauthorized)
    (asserts! (is-ngo-active ngo) err-ngo-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (and (>= quarter u1) (<= quarter u4)) err-invalid-period)
    
    (map-set donations transaction-id {
      ngo: ngo,
      donor: tx-sender,
      amount: amount,
      currency: currency,
      purpose: purpose,
      timestamp: stacks-block-height,
      fiscal-year: fiscal-year,
      quarter: quarter
    })
    
    (match (map-get? ngos ngo)
      ngo-data
        (map-set ngos ngo (merge ngo-data {
          total-donations: (+ (get total-donations ngo-data) amount),
          current-balance: (+ (get current-balance ngo-data) amount)
        }))
      false
    )
    
    (var-set transaction-count (+ transaction-id u1))
    (ok transaction-id)
  )
)

;; Record an expenditure
(define-public (record-expenditure
    (ngo principal)
    (amount uint)
    (category (string-ascii 50))
    (description (string-ascii 200))
    (recipient (string-ascii 100))
    (fiscal-year uint)
    (quarter uint)
  )
  (let
    (
      (transaction-id (var-get transaction-count))
    )
    (asserts! (is-ngo-admin ngo) err-unauthorized)
    (asserts! (is-ngo-active ngo) err-ngo-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (and (>= quarter u1) (<= quarter u4)) err-invalid-period)
    
    (match (map-get? ngos ngo)
      ngo-data
        (begin
          (asserts! (>= (get current-balance ngo-data) amount) err-insufficient-balance)
          (map-set expenditures transaction-id {
            ngo: ngo,
            amount: amount,
            category: category,
            description: description,
            recipient: recipient,
            approved-by: tx-sender,
            timestamp: stacks-block-height,
            fiscal-year: fiscal-year,
            quarter: quarter,
            verified: false
          })
          
          (map-set ngos ngo (merge ngo-data {
            total-expenditures: (+ (get total-expenditures ngo-data) amount),
            current-balance: (- (get current-balance ngo-data) amount)
          }))
          
          (var-set transaction-count (+ transaction-id u1))
          (ok transaction-id)
        )
      err-not-found
    )
  )
)

;; Submit quarterly report
(define-public (submit-quarterly-report
    (ngo principal)
    (fiscal-year uint)
    (quarter uint)
    (opening-balance uint)
    (total-donations uint)
    (total-expenditures uint)
    (closing-balance uint)
    (document-hash (string-ascii 64))
  )
  (let
    (
      (report-id (var-get report-count))
    )
    (asserts! (is-ngo-admin ngo) err-unauthorized)
    (asserts! (is-ngo-active ngo) err-ngo-inactive)
    (asserts! (and (>= quarter u1) (<= quarter u4)) err-invalid-period)
    
    (map-set quarterly-reports report-id {
      ngo: ngo,
      fiscal-year: fiscal-year,
      quarter: quarter,
      opening-balance: opening-balance,
      total-donations: total-donations,
      total-expenditures: total-expenditures,
      closing-balance: closing-balance,
      document-hash: document-hash,
      submitted-at: stacks-block-height,
      submitted-by: tx-sender,
      verified: false,
      verified-by: none,
      verified-at: none
    })
    
    (var-set report-count (+ report-id u1))
    (ok report-id)
  )
)

;; Verify quarterly report
(define-public (verify-report (report-id uint))
  (begin
    (match (map-get? quarterly-reports report-id)
      report-data
        (begin
          (asserts! (is-assigned-auditor (get ngo report-data) tx-sender) err-not-auditor)
          (asserts! (not (get verified report-data)) err-already-verified)
          
          (map-set quarterly-reports report-id (merge report-data {
            verified: true,
            verified-by: (some tx-sender),
            verified-at: (some stacks-block-height)
          }))
          (ok true)
        )
      err-not-found
    )
  )
)

;; Submit audit opinion
(define-public (submit-audit-opinion
    (ngo principal)
    (fiscal-year uint)
    (opinion-type (string-ascii 50))
    (findings (string-ascii 500))
    (recommendations (string-ascii 500))
    (compliance-score uint)
  )
  (let
    (
      (audit-id (var-get audit-count))
    )
    (asserts! (is-assigned-auditor ngo tx-sender) err-not-auditor)
    (asserts! (is-some (map-get? ngos ngo)) err-not-found)
    (asserts! (<= compliance-score u100) err-invalid-status)
    
    (map-set audit-opinions audit-id {
      ngo: ngo,
      auditor: tx-sender,
      fiscal-year: fiscal-year,
      opinion-type: opinion-type,
      findings: findings,
      recommendations: recommendations,
      compliance-score: compliance-score,
      audit-date: stacks-block-height
    })
    
    (match (map-get? ngos ngo)
      ngo-data
        (map-set ngos ngo (merge ngo-data {
          compliance-score: compliance-score,
          last-audit-date: stacks-block-height
        }))
      false
    )
    
    (match (map-get? auditors tx-sender)
      auditor-data
        (map-set auditors tx-sender (merge auditor-data {
          audits-completed: (+ (get audits-completed auditor-data) u1)
        }))
      false
    )
    
    (var-set audit-count (+ audit-id u1))
    (ok audit-id)
  )
)

;; Flag discrepancy
(define-public (flag-discrepancy
    (ngo principal)
    (transaction-id uint)
    (transaction-type (string-ascii 20))
    (reason (string-ascii 300))
  )
  (let
    (
      (flag-id (var-get audit-count))
    )
    (asserts! (is-assigned-auditor ngo tx-sender) err-not-auditor)
    
    (map-set discrepancy-flags flag-id {
      ngo: ngo,
      transaction-id: transaction-id,
      transaction-type: transaction-type,
      flagged-by: tx-sender,
      reason: reason,
      flagged-at: stacks-block-height,
      resolved: false
    })
    
    (ok flag-id)
  )
)

;; Update NGO status
(define-public (update-ngo-status (ngo principal) (new-status (string-ascii 20)))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-ngo-admin ngo)) err-unauthorized)
    (match (map-get? ngos ngo)
      ngo-data
        (begin
          (map-set ngos ngo (merge ngo-data { status: new-status }))
          (ok true)
        )
      err-not-found
    )
  )
)

;; Transfer admin rights
(define-public (transfer-admin-rights (ngo principal) (new-admin principal))
  (begin
    (asserts! (is-ngo-admin ngo) err-unauthorized)
    (match (map-get? ngos ngo)
      ngo-data
        (begin
          (map-set ngos ngo (merge ngo-data { admin: new-admin }))
          (ok true)
        )
      err-not-found
    )
  )
)

;; Update compliance score
(define-public (update-compliance-score (ngo principal) (score uint))
  (begin
    (asserts! (is-assigned-auditor ngo tx-sender) err-not-auditor)
    (asserts! (<= score u100) err-invalid-status)
    (match (map-get? ngos ngo)
      ngo-data
        (begin
          (map-set ngos ngo (merge ngo-data { compliance-score: score }))
          (ok true)
        )
      err-not-found
    )
  )
)

;; Read-only functions

(define-read-only (get-ngo-details (ngo principal))
  (ok (map-get? ngos ngo))
)

(define-read-only (get-auditor-details (auditor principal))
  (ok (map-get? auditors auditor))
)

(define-read-only (get-donation (transaction-id uint))
  (ok (map-get? donations transaction-id))
)

(define-read-only (get-expenditure (transaction-id uint))
  (ok (map-get? expenditures transaction-id))
)

(define-read-only (get-quarterly-report (report-id uint))
  (ok (map-get? quarterly-reports report-id))
)

(define-read-only (get-audit-opinion (audit-id uint))
  (ok (map-get? audit-opinions audit-id))
)

(define-read-only (get-discrepancy-flag (flag-id uint))
  (ok (map-get? discrepancy-flags flag-id))
)

(define-read-only (get-ngo-financial-summary (ngo principal))
  (match (map-get? ngos ngo)
    ngo-data
      (ok {
        total-donations: (get total-donations ngo-data),
        total-expenditures: (get total-expenditures ngo-data),
        current-balance: (get current-balance ngo-data),
        compliance-score: (get compliance-score ngo-data)
      })
    err-not-found
  )
)

(define-read-only (check-compliance-status (ngo principal))
  (match (map-get? ngos ngo)
    ngo-data
      (ok {
        status: (get status ngo-data),
        compliance-score: (get compliance-score ngo-data),
        last-audit-date: (get last-audit-date ngo-data)
      })
    err-not-found
  )
)

(define-read-only (is-auditor-assigned (ngo principal) (auditor principal))
  (ok (is-assigned-auditor ngo auditor))
)

(define-read-only (get-total-ngos)
  (ok (var-get ngo-count))
)

(define-read-only (get-total-transactions)
  (ok (var-get transaction-count))
)

(define-read-only (get-total-reports)
  (ok (var-get report-count))
)

(define-read-only (get-total-audits)
  (ok (var-get audit-count))
)

;; title: ngo-audit
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

