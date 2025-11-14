;; Building Permit Approval System
;; A transparent on-chain system for managing construction permits with milestone verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-payment (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-milestone (err u106))
(define-constant err-not-inspector (err u107))
(define-constant err-milestone-order (err u108))
(define-constant err-already-completed (err u109))
(define-constant err-invalid-amount (err u110))

;; Permit status types
(define-constant status-pending u0)
(define-constant status-approved u1)
(define-constant status-rejected u2)
(define-constant status-active u3)
(define-constant status-completed u4)
(define-constant status-cancelled u5)

;; Configuration
(define-constant max-milestones u10)
(define-constant min-permit-fee u1000000) ;; 1 STX minimum

;; Data Variables
(define-data-var permit-nonce uint u0)
(define-data-var total-permits-issued uint u0)
(define-data-var total-fees-collected uint u0)
(define-data-var municipal-treasury uint u0)

;; Data Maps
(define-map permits
  uint
  {
    applicant: principal,
    property-address: (string-ascii 256),
    project-description: (string-ascii 512),
    estimated-duration: uint,
    application-fee: uint,
    status: uint,
    total-milestones: uint,
    completed-milestones: uint,
    submitted-at: uint,
    approved-at: uint,
    completed-at: uint
  }
)

(define-map inspectors
  principal
  {
    registered-at: uint,
    active: bool,
    total-inspections: uint
  }
)

(define-map milestones
  { permit-id: uint, milestone-number: uint }
  {
    description: (string-ascii 256),
    verified-by: principal,
    verified-at: uint,
    notes: (string-ascii 512)
  }
)

(define-map permit-applicant-count principal uint)

;; Read-only functions

(define-read-only (get-permit (permit-id uint))
  (map-get? permits permit-id)
)

(define-read-only (get-inspector (inspector principal))
  (map-get? inspectors inspector)
)

(define-read-only (get-milestone (permit-id uint) (milestone-number uint))
  (map-get? milestones { permit-id: permit-id, milestone-number: milestone-number })
)

(define-read-only (is-inspector (address principal))
  (match (map-get? inspectors address)
    inspector (get active inspector)
    false
  )
)

(define-read-only (get-permit-count-for-applicant (applicant principal))
  (default-to u0 (map-get? permit-applicant-count applicant))
)

(define-read-only (get-total-permits-issued)
  (var-get total-permits-issued)
)

(define-read-only (get-total-fees-collected)
  (var-get total-fees-collected)
)

(define-read-only (get-municipal-treasury)
  (var-get municipal-treasury)
)

(define-read-only (get-current-permit-nonce)
  (var-get permit-nonce)
)

;; Private functions

(define-private (increment-applicant-count (applicant principal))
  (let
    (
      (current-count (get-permit-count-for-applicant applicant))
    )
    (map-set permit-applicant-count applicant (+ current-count u1))
  )
)

;; Public functions

(define-public (submit-permit-application
  (property-address (string-ascii 256))
  (project-description (string-ascii 512))
  (estimated-duration uint)
  (total-milestones uint)
  (application-fee uint)
  )
  (let
    (
      (permit-id (var-get permit-nonce))
    )
    (asserts! (>= application-fee min-permit-fee) err-insufficient-payment)
    (asserts! (<= total-milestones max-milestones) err-invalid-milestone)
    (asserts! (> total-milestones u0) err-invalid-milestone)
    
    (try! (stx-transfer? application-fee tx-sender (as-contract tx-sender)))
    
    (map-set permits permit-id
      {
        applicant: tx-sender,
        property-address: property-address,
        project-description: project-description,
        estimated-duration: estimated-duration,
        application-fee: application-fee,
        status: status-pending,
        total-milestones: total-milestones,
        completed-milestones: u0,
        submitted-at: stacks-block-height,
        approved-at: u0,
        completed-at: u0
      }
    )
    
    (increment-applicant-count tx-sender)
    (var-set permit-nonce (+ permit-id u1))
    (var-set total-permits-issued (+ (var-get total-permits-issued) u1))
    (var-set total-fees-collected (+ (var-get total-fees-collected) application-fee))
    
    (ok permit-id)
  )
)

(define-public (approve-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (map-set permits permit-id
      (merge permit {
        status: status-approved,
        approved-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

(define-public (reject-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
      (refund-amount (get application-fee permit))
      (applicant (get applicant permit))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (try! (as-contract (stx-transfer? refund-amount tx-sender applicant)))
    
    (map-set permits permit-id
      (merge permit { status: status-rejected })
    )
    
    (ok true)
  )
)

(define-public (activate-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-approved) err-invalid-status)
    
    (map-set permits permit-id
      (merge permit { status: status-active })
    )
    
    (ok true)
  )
)

(define-public (register-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? inspectors inspector)) err-already-exists)
    
    (map-set inspectors inspector
      {
        registered-at: stacks-block-height,
        active: true,
        total-inspections: u0
      }
    )
    
    (ok true)
  )
)

(define-public (deactivate-inspector (inspector principal))
  (let
    (
      (inspector-data (unwrap! (map-get? inspectors inspector) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set inspectors inspector
      (merge inspector-data { active: false })
    )
    
    (ok true)
  )
)

(define-public (verify-milestone
  (permit-id uint)
  (milestone-number uint)
  (description (string-ascii 256))
  (notes (string-ascii 512))
  )
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
      (inspector-data (unwrap! (map-get? inspectors tx-sender) err-not-inspector))
      (expected-milestone (+ (get completed-milestones permit) u1))
    )
    (asserts! (get active inspector-data) err-not-inspector)
    (asserts! (is-eq (get status permit) status-active) err-invalid-status)
    (asserts! (is-eq milestone-number expected-milestone) err-milestone-order)
    (asserts! (<= milestone-number (get total-milestones permit)) err-invalid-milestone)
    (asserts! (is-none (map-get? milestones { permit-id: permit-id, milestone-number: milestone-number }))
              err-already-completed)
    
    (map-set milestones
      { permit-id: permit-id, milestone-number: milestone-number }
      {
        description: description,
        verified-by: tx-sender,
        verified-at: stacks-block-height,
        notes: notes
      }
    )
    
    (map-set permits permit-id
      (merge permit {
        completed-milestones: milestone-number
      })
    )
    
    (map-set inspectors tx-sender
      (merge inspector-data {
        total-inspections: (+ (get total-inspections inspector-data) u1)
      })
    )
    
    (ok true)
  )
)

(define-public (complete-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
      (fee-amount (get application-fee permit))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status permit) status-active) err-invalid-status)
    (asserts! (is-eq (get completed-milestones permit) (get total-milestones permit))
              err-invalid-milestone)
    
    (try! (as-contract (stx-transfer? fee-amount tx-sender contract-owner)))
    
    (map-set permits permit-id
      (merge permit {
        status: status-completed,
        completed-at: stacks-block-height
      })
    )
    
    (var-set municipal-treasury (+ (var-get municipal-treasury) fee-amount))
    
    (ok true)
  )
)

(define-public (cancel-permit (permit-id uint))
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
      (refund-amount (get application-fee permit))
      (applicant (get applicant permit))
    )
    (asserts! (is-eq tx-sender applicant) err-unauthorized)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (try! (as-contract (stx-transfer? refund-amount tx-sender applicant)))
    
    (map-set permits permit-id
      (merge permit { status: status-cancelled })
    )
    
    (ok true)
  )
)

(define-public (update-permit-description
  (permit-id uint)
  (new-description (string-ascii 512))
  )
  (let
    (
      (permit (unwrap! (map-get? permits permit-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get applicant permit)) err-unauthorized)
    (asserts! (is-eq (get status permit) status-pending) err-invalid-status)
    
    (map-set permits permit-id
      (merge permit { project-description: new-description })
    )
    
    (ok true)
  )
)

(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    (ok true)
  )
)

;; title: building-permit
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

