;; Foster Care Case Management Contract
;; Manages case documentation, child profiles, and case tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CASE-NOT-FOUND (err u101))
(define-constant ERR-CHILD-NOT-FOUND (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-INVALID-INPUT (err u104))
(define-constant ERR-ALREADY-EXISTS (err u105))
(define-constant ERR-ACCESS-DENIED (err u106))

;; Data Variables
(define-data-var next-case-id uint u1)
(define-data-var next-child-id uint u1)

;; Case Status Constants
(define-constant STATUS-OPEN u1)
(define-constant STATUS-INVESTIGATION u2)
(define-constant STATUS-PLACEMENT u3)
(define-constant STATUS-MONITORING u4)
(define-constant STATUS-CLOSED u5)

;; User Role Constants
(define-constant ROLE-ADMIN u1)
(define-constant ROLE-CASE-WORKER u2)
(define-constant ROLE-SUPERVISOR u3)
(define-constant ROLE-AGENCY u4)

;; Data Maps
(define-map cases
  { case-id: uint }
  {
    child-id: uint,
    assigned-worker: principal,
    agency: principal,
    status: uint,
    priority: uint,
    created-at: uint,
    updated-at: uint,
    notes-hash: (buff 32),
    is-active: bool
  }
)

(define-map children
  { child-id: uint }
  {
    name-hash: (buff 32),
    age: uint,
    gender: (string-ascii 10),
    medical-needs: (string-ascii 500),
    special-requirements: (string-ascii 500),
    placement-type: (string-ascii 50),
    created-at: uint,
    updated-at: uint,
    is-active: bool
  }
)

(define-map case-workers
  { worker: principal }
  {
    name: (string-ascii 100),
    agency: principal,
    role: uint,
    active-cases: uint,
    max-cases: uint,
    certified: bool,
    created-at: uint
  }
)

(define-map agencies
  { agency: principal }
  {
    name: (string-ascii 200),
    license-number: (string-ascii 50),
    contact-info: (string-ascii 300),
    active-cases: uint,
    capacity: uint,
    certified: bool,
    created-at: uint
  }
)

(define-map case-history
  { case-id: uint, entry-id: uint }
  {
    action: (string-ascii 100),
    details-hash: (buff 32),
    performed-by: principal,
    timestamp: uint
  }
)

(define-map user-permissions
  { user: principal }
  {
    role: uint,
    agency: principal,
    can-create-cases: bool,
    can-modify-cases: bool,
    can-view-sensitive: bool,
    active: bool
  }
)

;; Private Functions
(define-private (is-authorized (user principal) (required-role uint))
  (match (map-get? user-permissions { user: user })
    permission (and
      (get active permission)
      (>= (get role permission) required-role)
    )
    false
  )
)

(define-private (can-access-case (user principal) (case-id uint))
  (match (map-get? cases { case-id: case-id })
    case-data (or
      (is-eq user (get assigned-worker case-data))
      (is-eq user (get agency case-data))
      (is-authorized user ROLE-SUPERVISOR)
    )
    false
  )
)

(define-private (is-valid-status (status uint))
  (and (>= status STATUS-OPEN) (<= status STATUS-CLOSED))
)

(define-private (increment-case-id)
  (let ((current-id (var-get next-case-id)))
    (var-set next-case-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-child-id)
  (let ((current-id (var-get next-child-id)))
    (var-set next-child-id (+ current-id u1))
    current-id
  )
)

;; Public Functions

;; Register a new agency
(define-public (register-agency (name (string-ascii 200)) (license-number (string-ascii 50)) (contact-info (string-ascii 300)) (capacity uint))
  (begin
    (asserts! (is-authorized tx-sender ROLE-ADMIN) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len license-number) u0) ERR-INVALID-INPUT)
    (asserts! (> capacity u0) ERR-INVALID-INPUT)
    (asserts! (is-none (map-get? agencies { agency: tx-sender })) ERR-ALREADY-EXISTS)

    (map-set agencies
      { agency: tx-sender }
      {
        name: name,
        license-number: license-number,
        contact-info: contact-info,
        active-cases: u0,
        capacity: capacity,
        certified: true,
        created-at: block-height
      }
    )
    (ok tx-sender)
  )
)

;; Register a new case worker
(define-public (register-case-worker (worker principal) (name (string-ascii 100)) (agency principal) (role uint) (max-cases uint))
  (begin
    (asserts! (is-authorized tx-sender ROLE-ADMIN) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (and (>= role ROLE-CASE-WORKER) (<= role ROLE-AGENCY)) ERR-INVALID-INPUT)
    (asserts! (> max-cases u0) ERR-INVALID-INPUT)
    (asserts! (is-some (map-get? agencies { agency: agency })) ERR-INVALID-INPUT)

    (map-set case-workers
      { worker: worker }
      {
        name: name,
        agency: agency,
        role: role,
        active-cases: u0,
        max-cases: max-cases,
        certified: true,
        created-at: block-height
      }
    )

    (map-set user-permissions
      { user: worker }
      {
        role: role,
        agency: agency,
        can-create-cases: true,
        can-modify-cases: true,
        can-view-sensitive: (>= role ROLE-SUPERVISOR),
        active: true
      }
    )
    (ok worker)
  )
)

;; Create a new child profile
(define-public (create-child-profile (name-hash (buff 32)) (age uint) (gender (string-ascii 10)) (medical-needs (string-ascii 500)) (special-requirements (string-ascii 500)) (placement-type (string-ascii 50)))
  (let ((child-id (increment-child-id)))
    (begin
      (asserts! (is-authorized tx-sender ROLE-CASE-WORKER) ERR-NOT-AUTHORIZED)
      (asserts! (> age u0) ERR-INVALID-INPUT)
      (asserts! (< age u18) ERR-INVALID-INPUT)
      (asserts! (> (len gender) u0) ERR-INVALID-INPUT)
      (asserts! (> (len placement-type) u0) ERR-INVALID-INPUT)

      (map-set children
        { child-id: child-id }
        {
          name-hash: name-hash,
          age: age,
          gender: gender,
          medical-needs: medical-needs,
          special-requirements: special-requirements,
          placement-type: placement-type,
          created-at: block-height,
          updated-at: block-height,
          is-active: true
        }
      )
      (ok child-id)
    )
  )
)

;; Create a new case
(define-public (create-case (child-id uint) (assigned-worker principal) (priority uint) (notes-hash (buff 32)))
  (let ((case-id (increment-case-id)))
    (begin
      (asserts! (is-authorized tx-sender ROLE-CASE-WORKER) ERR-NOT-AUTHORIZED)
      (asserts! (is-some (map-get? children { child-id: child-id })) ERR-CHILD-NOT-FOUND)
      (asserts! (is-some (map-get? case-workers { worker: assigned-worker })) ERR-INVALID-INPUT)
      (asserts! (and (>= priority u1) (<= priority u5)) ERR-INVALID-INPUT)

      (match (map-get? case-workers { worker: assigned-worker })
        worker-data (begin
          (asserts! (< (get active-cases worker-data) (get max-cases worker-data)) ERR-INVALID-INPUT)

          (map-set cases
            { case-id: case-id }
            {
              child-id: child-id,
              assigned-worker: assigned-worker,
              agency: (get agency worker-data),
              status: STATUS-OPEN,
              priority: priority,
              created-at: block-height,
              updated-at: block-height,
              notes-hash: notes-hash,
              is-active: true
            }
          )

          ;; Update worker's active case count
          (map-set case-workers
            { worker: assigned-worker }
            (merge worker-data { active-cases: (+ (get active-cases worker-data) u1) })
          )

          ;; Add to case history
          (map-set case-history
            { case-id: case-id, entry-id: u1 }
            {
              action: "CASE_CREATED",
              details-hash: notes-hash,
              performed-by: tx-sender,
              timestamp: block-height
            }
          )
          (ok case-id)
        )
        ERR-INVALID-INPUT
      )
    )
  )
)

;; Update case status
(define-public (update-case-status (case-id uint) (new-status uint) (notes-hash (buff 32)))
  (begin
    (asserts! (can-access-case tx-sender case-id) ERR-ACCESS-DENIED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)

    (match (map-get? cases { case-id: case-id })
      case-data (begin
        (map-set cases
          { case-id: case-id }
          (merge case-data {
            status: new-status,
            updated-at: block-height
          })
        )

        ;; Add to case history
        (map-set case-history
          { case-id: case-id, entry-id: (+ block-height case-id) }
          {
            action: "STATUS_UPDATED",
            details-hash: notes-hash,
            performed-by: tx-sender,
            timestamp: block-height
          }
        )
        (ok true)
      )
      ERR-CASE-NOT-FOUND
    )
  )
)

;; Update child profile
(define-public (update-child-profile (child-id uint) (age uint) (medical-needs (string-ascii 500)) (special-requirements (string-ascii 500)))
  (begin
    (asserts! (is-authorized tx-sender ROLE-CASE-WORKER) ERR-NOT-AUTHORIZED)
    (asserts! (> age u0) ERR-INVALID-INPUT)
    (asserts! (< age u18) ERR-INVALID-INPUT)

    (match (map-get? children { child-id: child-id })
      child-data (begin
        (map-set children
          { child-id: child-id }
          (merge child-data {
            age: age,
            medical-needs: medical-needs,
            special-requirements: special-requirements,
            updated-at: block-height
          })
        )
        (ok true)
      )
      ERR-CHILD-NOT-FOUND
    )
  )
)

;; Read-only functions

;; Get case information
(define-read-only (get-case (case-id uint))
  (map-get? cases { case-id: case-id })
)

;; Get child profile
(define-read-only (get-child-profile (child-id uint))
  (map-get? children { child-id: child-id })
)

;; Get case worker information
(define-read-only (get-case-worker (worker principal))
  (map-get? case-workers { worker: worker })
)

;; Get agency information
(define-read-only (get-agency (agency principal))
  (map-get? agencies { agency: agency })
)

;; Get user permissions
(define-read-only (get-user-permissions (user principal))
  (map-get? user-permissions { user: user })
)

;; Get case history entry
(define-read-only (get-case-history (case-id uint) (entry-id uint))
  (map-get? case-history { case-id: case-id, entry-id: entry-id })
)

;; Check if user can access case
(define-read-only (check-case-access (user principal) (case-id uint))
  (can-access-case user case-id)
)

;; Get current case and child ID counters
(define-read-only (get-next-case-id)
  (var-get next-case-id)
)

(define-read-only (get-next-child-id)
  (var-get next-child-id)
)
