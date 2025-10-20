;; Transfer Registry Smart Contract
;; Records transfer requests and approvals between institutions

(define-constant ERR-UNAUTHORIZED (err u300))
(define-constant ERR-TRANSFER-NOT-FOUND (err u301))
(define-constant ERR-TRANSFER-EXISTS (err u302))
(define-constant ERR-INVALID-INPUT (err u303))
(define-constant ERR-INVALID-STATUS (err u304))

(define-constant CONTRACT-OWNER tx-sender)

;; Transfer status
(define-constant STATUS-REQUESTED u1)
(define-constant STATUS-REVIEW u2)
(define-constant STATUS-APPROVED u3)
(define-constant STATUS-REJECTED u4)
(define-constant STATUS-COMPLETED u5)

;; Transfer record
(define-map transfers
  { transfer-id: (string-ascii 50) }
  {
    student-id: (string-ascii 50),
    source-institution: (string-ascii 100),
    destination-institution: (string-ascii 100),
    program: (string-ascii 100),
    documents-hash: (string-ascii 100),
    requested-at: uint,
    status: uint,
    last-updated: uint,
    requested-by: principal,
    approved-by: (optional principal),
    notes: (string-ascii 200)
  }
)

;; Institution roles
(define-map institution-admins
  { institution: (string-ascii 100) }
  { admin: principal, set-at: uint }
)

;; Public: assign institution admin
(define-public (assign-institution-admin (institution (string-ascii 100)) (admin principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set institution-admins { institution: institution } { admin: admin, set-at: stacks-block-height })
    (ok true)
  )
)

;; Public: initiate transfer
(define-public (initiate-transfer
  (transfer-id (string-ascii 50))
  (student-id (string-ascii 50))
  (source (string-ascii 100))
  (destination (string-ascii 100))
  (program (string-ascii 100))
  (documents-hash (string-ascii 100))
  (notes (string-ascii 200))
)
  (let ((existing (map-get? transfers { transfer-id: transfer-id })))
    (asserts! (> (len transfer-id) u0) ERR-INVALID-INPUT)
    (asserts! (is-none existing) ERR-TRANSFER-EXISTS)
    (map-set transfers { transfer-id: transfer-id }
      {
        student-id: student-id,
        source-institution: source,
        destination-institution: destination,
        program: program,
        documents-hash: documents-hash,
        requested-at: stacks-block-height,
        status: STATUS-REQUESTED,
        last-updated: stacks-block-height,
        requested-by: tx-sender,
        approved-by: none,
        notes: notes
      })
    (ok true)
  )
)

;; Read-only: get transfer
(define-read-only (get-transfer (transfer-id (string-ascii 50)))
  (map-get? transfers { transfer-id: transfer-id })
)

(define-read-only (is-institution-admin (institution (string-ascii 100)) (user principal))
  (let ((rec (map-get? institution-admins { institution: institution })))
    (and (is-some rec) (is-eq (get admin (unwrap-panic rec)) user))
  )
)

(define-read-only (valid-status (s uint))
  (or (is-eq s STATUS-REQUESTED)
      (is-eq s STATUS-REVIEW)
      (is-eq s STATUS-APPROVED)
      (is-eq s STATUS-REJECTED)
      (is-eq s STATUS-COMPLETED))
)

;; Public: update status (source or destination admin only)
(define-public (update-transfer-status
  (transfer-id (string-ascii 50))
  (new-status uint)
  (notes (string-ascii 200))
)
  (let ((t (unwrap! (map-get? transfers { transfer-id: transfer-id }) ERR-TRANSFER-NOT-FOUND)))
    (asserts! (valid-status new-status) ERR-INVALID-STATUS)
    (asserts! (or (is-institution-admin (get source-institution t) tx-sender)
                  (is-institution-admin (get destination-institution t) tx-sender))
             ERR-UNAUTHORIZED)
    (map-set transfers { transfer-id: transfer-id }
      (merge t { status: new-status, last-updated: stacks-block-height, notes: notes,
                 approved-by: (if (is-eq new-status STATUS-APPROVED) (some tx-sender) (get approved-by t)) }))
    (ok true)
  )
)

;; Public: move to review
(define-public (mark-under-review (transfer-id (string-ascii 50)))
  (let ((t (unwrap! (map-get? transfers { transfer-id: transfer-id }) ERR-TRANSFER-NOT-FOUND)))
    (asserts! (or (is-institution-admin (get source-institution t) tx-sender)
                  (is-institution-admin (get destination-institution t) tx-sender))
             ERR-UNAUTHORIZED)
    (map-set transfers { transfer-id: transfer-id }
      (merge t { status: STATUS-REVIEW, last-updated: stacks-block-height }))
    (ok true)
  )
)

;; Read-only: list by student (simple cursor by prefix via id pattern not supported, provide example one-by-one)
;; In lieu of iteration, provide an accessor to check current status quickly
(define-read-only (is-transfer-approved (transfer-id (string-ascii 50)))
  (let ((t (map-get? transfers { transfer-id: transfer-id })))
    (if (is-some t)
      (is-eq (get status (unwrap-panic t)) STATUS-APPROVED)
      false))
)

;; title: transfer-registry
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

