;; Academic Credit Verification Smart Contract
;; Validates and transfers course credits securely

(define-constant ERR-UNAUTHORIZED (err u400))
(define-constant ERR-CREDIT-NOT-FOUND (err u401))
(define-constant ERR-CREDIT-EXISTS (err u402))
(define-constant ERR-INVALID-INPUT (err u403))
(define-constant ERR-INVALID-GRADE (err u404))
(define-constant ERR-INVALID-CREDITS (err u405))

(define-constant CONTRACT-OWNER tx-sender)

;; Grade points
(define-constant GRADE-A u4)
(define-constant GRADE-B u3)
(define-constant GRADE-C u2)
(define-constant GRADE-D u1)
(define-constant GRADE-F u0)

;; Academic records
(define-map student-records
  { student-id: (string-ascii 50) }
  {
    total-credits: uint,
    total-grade-points: uint,
    gpa: uint,
    institution: (string-ascii 100),
    last-updated: uint
  }
)

;; Course credits
(define-map course-credits
  { student-id: (string-ascii 50), course-id: (string-ascii 50) }
  {
    course-name: (string-ascii 100),
    credits: uint,
    grade: (string-ascii 2),
    grade-points: uint,
    semester: (string-ascii 20),
    year: uint,
    institution: (string-ascii 100),
    verified: bool,
    verified-by: (optional principal),
    verified-at: uint
  }
)

;; Credit equivalency mapping
(define-map course-equivalencies
  { source-course: (string-ascii 50), dest-institution: (string-ascii 100) }
  {
    equivalent-course: (string-ascii 50),
    credit-multiplier: uint, ;; in basis points (10000 = 1.0)
    created-by: principal,
    created-at: uint
  }
)

;; Institution verifiers
(define-map verifiers
  { verifier: principal }
  {
    institution: (string-ascii 100),
    authorized-by: principal,
    authorized-at: uint
  }
)

;; Public: authorize verifier
(define-public (authorize-verifier (verifier principal) (institution (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set verifiers { verifier: verifier }
      { institution: institution, authorized-by: tx-sender, authorized-at: stacks-block-height })
    (ok true)
  )
)

;; Private: convert letter grade to points
(define-private (letter-to-points (grade (string-ascii 2)))
  (if (is-eq grade "A")
    GRADE-A
    (if (is-eq grade "B")
      GRADE-B
      (if (is-eq grade "C")
        GRADE-C
        (if (is-eq grade "D")
          GRADE-D
          GRADE-F)))))

;; Public: register course credit
(define-public (register-credit
  (student-id (string-ascii 50))
  (course-id (string-ascii 50))
  (course-name (string-ascii 100))
  (credits uint)
  (grade (string-ascii 2))
  (semester (string-ascii 20))
  (year uint)
  (institution (string-ascii 100))
)
  (let (
    (existing (map-get? course-credits { student-id: student-id, course-id: course-id }))
    (grade-points (letter-to-points grade))
    (is-authorized-verifier (is-some (map-get? verifiers { verifier: tx-sender })))
  )
    (asserts! (> (len student-id) u0) ERR-INVALID-INPUT)
    (asserts! (> credits u0) ERR-INVALID-CREDITS)
    (asserts! (is-none existing) ERR-CREDIT-EXISTS)
    (asserts! (or is-authorized-verifier (is-eq tx-sender CONTRACT-OWNER)) ERR-UNAUTHORIZED)
    
    ;; Register the course credit
    (map-set course-credits { student-id: student-id, course-id: course-id }
      {
        course-name: course-name,
        credits: credits,
        grade: grade,
        grade-points: grade-points,
        semester: semester,
        year: year,
        institution: institution,
        verified: true,
        verified-by: (some tx-sender),
        verified-at: stacks-block-height
      })
    
    ;; Update student record
    (update-student-record student-id credits grade-points institution)
  )
)

;; Private: update student academic record
(define-private (update-student-record (student-id (string-ascii 50)) (credits uint) (grade-points uint) (institution (string-ascii 100)))
  (let (
    (current-record (default-to 
      { total-credits: u0, total-grade-points: u0, gpa: u0, institution: institution, last-updated: u0 }
      (map-get? student-records { student-id: student-id })
    ))
    (new-total-credits (+ (get total-credits current-record) credits))
    (new-total-grade-points (+ (get total-grade-points current-record) (* credits grade-points)))
    (new-gpa (if (> new-total-credits u0) (/ new-total-grade-points new-total-credits) u0))
  )
    (map-set student-records { student-id: student-id }
      {
        total-credits: new-total-credits,
        total-grade-points: new-total-grade-points,
        gpa: new-gpa,
        institution: institution,
        last-updated: stacks-block-height
      })
    (ok true)
  )
)

;; Public: set course equivalency
(define-public (set-course-equivalency
  (source-course (string-ascii 50))
  (dest-institution (string-ascii 100))
  (equivalent-course (string-ascii 50))
  (credit-multiplier uint)
)
  (let (
    (verifier-rec (map-get? verifiers { verifier: tx-sender }))
  )
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-some verifier-rec)) ERR-UNAUTHORIZED)
    (asserts! (> credit-multiplier u0) ERR-INVALID-INPUT)
    
    (map-set course-equivalencies 
      { source-course: source-course, dest-institution: dest-institution }
      {
        equivalent-course: equivalent-course,
        credit-multiplier: credit-multiplier,
        created-by: tx-sender,
        created-at: stacks-block-height
      })
    (ok true)
  )
)

;; Public: transfer credits
(define-public (transfer-credits
  (student-id (string-ascii 50))
  (source-course-id (string-ascii 50))
  (dest-institution (string-ascii 100))
)
  (let (
    (credit-record (unwrap! (map-get? course-credits { student-id: student-id, course-id: source-course-id }) ERR-CREDIT-NOT-FOUND))
    (equivalency (map-get? course-equivalencies { source-course: source-course-id, dest-institution: dest-institution }))
    (verifier-rec (map-get? verifiers { verifier: tx-sender }))
  )
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-some verifier-rec)) ERR-UNAUTHORIZED)
    (asserts! (get verified credit-record) ERR-UNAUTHORIZED)
    
    (if (is-some equivalency)
      (let (
        (equiv-data (unwrap-panic equivalency))
        (adjusted-credits (/ (* (get credits credit-record) (get credit-multiplier equiv-data)) u10000))
      )
        ;; Create new credit record for destination
        (map-set course-credits 
          { student-id: student-id, course-id: (get equivalent-course equiv-data) }
          (merge credit-record {
            credits: adjusted-credits,
            institution: dest-institution,
            verified-by: (some tx-sender),
            verified-at: stacks-block-height
          }))
        (ok adjusted-credits)
      )
      ;; No equivalency mapping, transfer as-is
      (begin
        (map-set course-credits 
          { student-id: student-id, course-id: source-course-id }
          (merge credit-record {
            institution: dest-institution,
            verified-by: (some tx-sender),
            verified-at: stacks-block-height
          }))
        (ok (get credits credit-record))
      )
    )
  )
)

;; Read-only: get student record
(define-read-only (get-student-record (student-id (string-ascii 50)))
  (map-get? student-records { student-id: student-id })
)

;; Read-only: get course credit
(define-read-only (get-course-credit (student-id (string-ascii 50)) (course-id (string-ascii 50)))
  (map-get? course-credits { student-id: student-id, course-id: course-id })
)

;; Read-only: get course equivalency
(define-read-only (get-course-equivalency (source-course (string-ascii 50)) (dest-institution (string-ascii 100)))
  (map-get? course-equivalencies { source-course: source-course, dest-institution: dest-institution })
)

;; Read-only: calculate GPA
(define-read-only (calculate-gpa (student-id (string-ascii 50)))
  (let ((record (map-get? student-records { student-id: student-id })))
    (if (is-some record)
      (let ((rec-data (unwrap-panic record)))
        (if (> (get total-credits rec-data) u0)
          (some (get gpa rec-data))
          (some u0)))
      none))
)

;; Read-only: verify course completion
(define-read-only (verify-course-completion (student-id (string-ascii 50)) (course-id (string-ascii 50)))
  (let ((credit-rec (map-get? course-credits { student-id: student-id, course-id: course-id })))
    (if (is-some credit-rec)
      (get verified (unwrap-panic credit-rec))
      false)
  )
)

;; Read-only: is authorized verifier
(define-read-only (is-authorized-verifier (verifier principal))
  (is-some (map-get? verifiers { verifier: verifier }))
)

;; title: academic-credit-verification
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

