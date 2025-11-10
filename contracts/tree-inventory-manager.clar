;; Municipal Tree Inventory Manager
;; Urban forestry platform cataloging street trees, scheduling maintenance, tracking disease outbreaks, and managing removal permits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-health (err u105))
(define-constant err-permit-exists (err u106))

;; Data Variables
(define-data-var tree-id-nonce uint u0)
(define-data-var maintenance-id-nonce uint u0)
(define-data-var permit-id-nonce uint u0)
(define-data-var disease-report-id-nonce uint u0)

;; Tree Health Status
(define-constant health-excellent u5)
(define-constant health-good u4)
(define-constant health-fair u3)
(define-constant health-poor u2)
(define-constant health-critical u1)
(define-constant health-dead u0)

;; Maintenance Priority
(define-constant priority-emergency u4)
(define-constant priority-urgent u3)
(define-constant priority-routine u2)
(define-constant priority-deferred u1)

;; Permit Status
(define-constant permit-submitted u0)
(define-constant permit-under-review u1)
(define-constant permit-approved u2)
(define-constant permit-denied u3)
(define-constant permit-completed u4)

;; Data Maps

;; Tree Registry
(define-map trees
    { tree-id: uint }
    {
        location: (string-ascii 200),
        latitude: int,
        longitude: int,
        species: (string-ascii 100),
        planted-date: uint,
        height: uint,
        diameter: uint,
        health-status: uint,
        last-inspection: uint,
        notes: (string-ascii 300),
        registered-by: principal,
        registered-at: uint
    }
)

;; Maintenance Records
(define-map maintenance-records
    { maintenance-id: uint }
    {
        tree-id: uint,
        maintenance-type: (string-ascii 50),
        priority: uint,
        scheduled-date: uint,
        completed-date: uint,
        assigned-to: principal,
        cost: uint,
        notes: (string-ascii 200),
        completed: bool,
        created-by: principal
    }
)

;; Disease Reports
(define-map disease-reports
    { report-id: uint }
    {
        tree-id: uint,
        disease-type: (string-ascii 100),
        severity: uint,
        reported-date: uint,
        treatment-applied: (string-ascii 200),
        treatment-date: uint,
        resolved: bool,
        reported-by: principal
    }
)

;; Removal Permits
(define-map permits
    { permit-id: uint }
    {
        tree-id: uint,
        permit-type: (string-ascii 50),
        reason: (string-ascii 300),
        applicant: principal,
        submitted-date: uint,
        status: uint,
        reviewed-by: (optional principal),
        review-date: uint,
        review-notes: (string-ascii 200)
    }
)

;; Tree Health History
(define-map health-history
    { tree-id: uint, inspection-date: uint }
    {
        health-status: uint,
        inspector: principal,
        notes: (string-ascii 200)
    }
)

;; Work Orders by Contractor
(define-map contractor-assignments
    { contractor: principal, maintenance-id: uint }
    {
        assigned-date: uint,
        accepted: bool,
        completed-date: uint
    }
)

;; Read-only functions

;; Get tree information
(define-read-only (get-tree (tree-id uint))
    (ok (map-get? trees { tree-id: tree-id }))
)

;; Get maintenance record
(define-read-only (get-maintenance-record (maintenance-id uint))
    (ok (map-get? maintenance-records { maintenance-id: maintenance-id }))
)

;; Get disease report
(define-read-only (get-disease-report (report-id uint))
    (ok (map-get? disease-reports { report-id: report-id }))
)

;; Get permit information
(define-read-only (get-permit (permit-id uint))
    (ok (map-get? permits { permit-id: permit-id }))
)

;; Get health history
(define-read-only (get-health-history (tree-id uint) (inspection-date uint))
    (ok (map-get? health-history { tree-id: tree-id, inspection-date: inspection-date }))
)

;; Check if tree needs maintenance
(define-read-only (needs-maintenance (tree-id uint))
    (match (map-get? trees { tree-id: tree-id })
        tree-data (ok (or
            (<= (get health-status tree-data) health-fair)
            (> (- block-height (get last-inspection tree-data)) u5000)
        ))
        (err err-not-found)
    )
)

;; Get contractor assignments
(define-read-only (get-contractor-assignment (contractor principal) (maintenance-id uint))
    (ok (map-get? contractor-assignments { contractor: contractor, maintenance-id: maintenance-id }))
)

;; Count trees by health status
(define-read-only (get-tree-health-status (tree-id uint))
    (match (map-get? trees { tree-id: tree-id })
        tree-data (ok (get health-status tree-data))
        (err err-not-found)
    )
)

;; Public functions

;; Register a new tree
(define-public (register-tree
    (location (string-ascii 200))
    (latitude int)
    (longitude int)
    (species (string-ascii 100))
    (planted-date uint)
    (height uint)
    (diameter uint)
    (health-status uint)
    (notes (string-ascii 300)))
    (let
        (
            (new-tree-id (+ (var-get tree-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= health-status health-excellent) err-invalid-health)
        (map-set trees
            { tree-id: new-tree-id }
            {
                location: location,
                latitude: latitude,
                longitude: longitude,
                species: species,
                planted-date: planted-date,
                height: height,
                diameter: diameter,
                health-status: health-status,
                last-inspection: block-height,
                notes: notes,
                registered-by: tx-sender,
                registered-at: block-height
            }
        )
        (var-set tree-id-nonce new-tree-id)
        (ok new-tree-id)
    )
)

;; Update tree health status
(define-public (update-tree-health
    (tree-id uint)
    (new-health-status uint)
    (inspection-notes (string-ascii 200)))
    (let
        (
            (tree-data (unwrap! (map-get? trees { tree-id: tree-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-health-status health-excellent) err-invalid-health)
        
        ;; Update tree record
        (map-set trees
            { tree-id: tree-id }
            (merge tree-data {
                health-status: new-health-status,
                last-inspection: block-height
            })
        )
        
        ;; Record in health history
        (map-set health-history
            { tree-id: tree-id, inspection-date: block-height }
            {
                health-status: new-health-status,
                inspector: tx-sender,
                notes: inspection-notes
            }
        )
        
        (ok true)
    )
)

;; Schedule maintenance
(define-public (schedule-maintenance
    (tree-id uint)
    (maintenance-type (string-ascii 50))
    (priority uint)
    (scheduled-date uint)
    (assigned-to principal)
    (estimated-cost uint)
    (notes (string-ascii 200)))
    (let
        (
            (new-maintenance-id (+ (var-get maintenance-id-nonce) u1))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-some (map-get? trees { tree-id: tree-id })) err-not-found)
        (asserts! (<= priority priority-emergency) err-invalid-status)
        
        (map-set maintenance-records
            { maintenance-id: new-maintenance-id }
            {
                tree-id: tree-id,
                maintenance-type: maintenance-type,
                priority: priority,
                scheduled-date: scheduled-date,
                completed-date: u0,
                assigned-to: assigned-to,
                cost: estimated-cost,
                notes: notes,
                completed: false,
                created-by: tx-sender
            }
        )
        
        ;; Create contractor assignment
        (map-set contractor-assignments
            { contractor: assigned-to, maintenance-id: new-maintenance-id }
            {
                assigned-date: block-height,
                accepted: false,
                completed-date: u0
            }
        )
        
        (var-set maintenance-id-nonce new-maintenance-id)
        (ok new-maintenance-id)
    )
)

;; Complete maintenance
(define-public (complete-maintenance
    (maintenance-id uint)
    (actual-cost uint)
    (completion-notes (string-ascii 200)))
    (let
        (
            (maintenance-data (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) err-not-found))
            (assignment (unwrap! (map-get? contractor-assignments { contractor: tx-sender, maintenance-id: maintenance-id }) err-unauthorized))
        )
        (asserts! (is-eq tx-sender (get assigned-to maintenance-data)) err-unauthorized)
        (asserts! (not (get completed maintenance-data)) err-invalid-status)
        
        ;; Update maintenance record
        (map-set maintenance-records
            { maintenance-id: maintenance-id }
            (merge maintenance-data {
                completed: true,
                completed-date: block-height,
                cost: actual-cost,
                notes: completion-notes
            })
        )
        
        ;; Update contractor assignment
        (map-set contractor-assignments
            { contractor: tx-sender, maintenance-id: maintenance-id }
            (merge assignment {
                completed-date: block-height
            })
        )
        
        (ok true)
    )
)

;; Report disease or pest
(define-public (report-disease
    (tree-id uint)
    (disease-type (string-ascii 100))
    (severity uint)
    (description (string-ascii 200)))
    (let
        (
            (new-report-id (+ (var-get disease-report-id-nonce) u1))
        )
        (asserts! (is-some (map-get? trees { tree-id: tree-id })) err-not-found)
        
        (map-set disease-reports
            { report-id: new-report-id }
            {
                tree-id: tree-id,
                disease-type: disease-type,
                severity: severity,
                reported-date: block-height,
                treatment-applied: "",
                treatment-date: u0,
                resolved: false,
                reported-by: tx-sender
            }
        )
        
        (var-set disease-report-id-nonce new-report-id)
        (ok new-report-id)
    )
)

;; Apply treatment to diseased tree
(define-public (apply-treatment
    (report-id uint)
    (treatment-description (string-ascii 200)))
    (let
        (
            (report-data (unwrap! (map-get? disease-reports { report-id: report-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (get resolved report-data)) err-invalid-status)
        
        (map-set disease-reports
            { report-id: report-id }
            (merge report-data {
                treatment-applied: treatment-description,
                treatment-date: block-height,
                resolved: true
            })
        )
        
        (ok true)
    )
)

;; Submit removal permit
(define-public (submit-permit
    (tree-id uint)
    (permit-type (string-ascii 50))
    (reason (string-ascii 300)))
    (let
        (
            (new-permit-id (+ (var-get permit-id-nonce) u1))
        )
        (asserts! (is-some (map-get? trees { tree-id: tree-id })) err-not-found)
        
        (map-set permits
            { permit-id: new-permit-id }
            {
                tree-id: tree-id,
                permit-type: permit-type,
                reason: reason,
                applicant: tx-sender,
                submitted-date: block-height,
                status: permit-submitted,
                reviewed-by: none,
                review-date: u0,
                review-notes: ""
            }
        )
        
        (var-set permit-id-nonce new-permit-id)
        (ok new-permit-id)
    )
)

;; Review and approve/deny permit
(define-public (review-permit
    (permit-id uint)
    (approved bool)
    (review-notes (string-ascii 200)))
    (let
        (
            (permit-data (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get status permit-data) permit-submitted) err-invalid-status)
        
        (map-set permits
            { permit-id: permit-id }
            (merge permit-data {
                status: (if approved permit-approved permit-denied),
                reviewed-by: (some tx-sender),
                review-date: block-height,
                review-notes: review-notes
            })
        )
        
        (ok true)
    )
)

;; Mark permit as completed
(define-public (complete-permit (permit-id uint))
    (let
        (
            (permit-data (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (get status permit-data) permit-approved) err-invalid-status)
        
        (map-set permits
            { permit-id: permit-id }
            (merge permit-data { status: permit-completed })
        )
        
        (ok true)
    )
)

;; Update tree measurements
(define-public (update-tree-measurements
    (tree-id uint)
    (new-height uint)
    (new-diameter uint))
    (let
        (
            (tree-data (unwrap! (map-get? trees { tree-id: tree-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set trees
            { tree-id: tree-id }
            (merge tree-data {
                height: new-height,
                diameter: new-diameter
            })
        )
        
        (ok true)
    )
)

