;; title: green-impact-protocol
;; version: 1.0.0
;; summary: Green Impact Measurement Protocol for standardized environmental KPIs
;; description: A comprehensive system for organizations to register, submit, and track environmental KPI measurements with optional third-party attestation

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-INPUT (err u400))
(define-constant ERR-ALREADY-EXISTS (err u409))
(define-constant ERR-INACTIVE (err u410))
(define-constant ERR-OUT-OF-RANGE (err u411))

;; data vars
(define-data-var owner principal CONTRACT-OWNER)
(define-data-var kpi-seq uint u0)

;; data maps
(define-map kpis 
    { id: uint }
    { name: (string-ascii 64), unit: (string-ascii 16), min: int, max: int, description: (string-ascii 256), active: bool }
)

(define-map orgs 
    { org: principal }
    { name: (string-ascii 64), meta: (string-ascii 256), active: bool }
)

(define-map measurements 
    { org: principal, kpi-id: uint, period: (string-ascii 16) }
    { value: int, notes: (string-ascii 256), ts: uint, submitted-by: principal }
)

(define-map attestations 
    { org: principal, kpi-id: uint, period: (string-ascii 16), verifier: principal }
    { ok: bool, notes: (string-ascii 256), ts: uint }
)

(define-map aggregates 
    { kpi-id: uint }
    { count: uint, sum: int, min: int, max: int }
)

(define-map aggregates-by-org 
    { org: principal, kpi-id: uint }
    { count: uint, sum: int, min: int, max: int }
)

(define-map verifiers 
    { principal: principal }
    { active: bool }
)

;; public functions

;; Owner functions
(define-public (set-owner (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get owner)) ERR-NOT-AUTHORIZED)
        (var-set owner new-owner)
        (ok true)
    )
)

(define-public (add-kpi (name (string-ascii 64)) (unit (string-ascii 16)) (min int) (max int) (description (string-ascii 256)))
    (let ((kpi-id (+ (var-get kpi-seq) u1)))
        (asserts! (is-eq tx-sender (var-get owner)) ERR-NOT-AUTHORIZED)
        (asserts! (> (len name) u0) ERR-INVALID-INPUT)
        (asserts! (> (len unit) u0) ERR-INVALID-INPUT)
        (asserts! (<= min max) ERR-INVALID-INPUT)
        (map-set kpis { id: kpi-id } { name: name, unit: unit, min: min, max: max, description: description, active: true })
        (var-set kpi-seq kpi-id)
        (ok kpi-id)
    )
)

(define-public (toggle-kpi (kpi-id uint) (active bool))
    (let ((kpi-opt (map-get? kpis { id: kpi-id })))
        (asserts! (is-eq tx-sender (var-get owner)) ERR-NOT-AUTHORIZED)
        (asserts! (is-some kpi-opt) ERR-NOT-FOUND)
        (map-set kpis { id: kpi-id } (merge (unwrap-panic kpi-opt) { active: active }))
        (ok true)
    )
)

(define-public (add-verifier (verifier principal))
    (begin
        (asserts! (is-eq tx-sender (var-get owner)) ERR-NOT-AUTHORIZED)
        (map-set verifiers { principal: verifier } { active: true })
        (ok true)
    )
)

(define-public (toggle-verifier (verifier principal) (active bool))
    (begin
        (asserts! (is-eq tx-sender (var-get owner)) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? verifiers { principal: verifier })) ERR-NOT-FOUND)
        (map-set verifiers { principal: verifier } { active: active })
        (ok true)
    )
)

;; Organization functions
(define-public (register-org (name (string-ascii 64)) (meta (string-ascii 256)))
    (begin
        (asserts! (> (len name) u0) ERR-INVALID-INPUT)
        (asserts! (is-none (map-get? orgs { org: tx-sender })) ERR-ALREADY-EXISTS)
        (map-set orgs { org: tx-sender } { name: name, meta: meta, active: true })
        (ok true)
    )
)

(define-public (update-org (name (string-ascii 64)) (meta (string-ascii 256)))
    (let ((org-opt (map-get? orgs { org: tx-sender })))
        (asserts! (> (len name) u0) ERR-INVALID-INPUT)
        (asserts! (is-some org-opt) ERR-NOT-FOUND)
        (map-set orgs { org: tx-sender } { name: name, meta: meta, active: true })
        (ok true)
    )
)

(define-public (submit-measurement (kpi-id uint) (period (string-ascii 16)) (value int) (notes (string-ascii 256)))
    (let 
        (
            (kpi-opt (map-get? kpis { id: kpi-id }))
            (org-opt (map-get? orgs { org: tx-sender }))
            (existing-measurement (map-get? measurements { org: tx-sender, kpi-id: kpi-id, period: period }))
        )
        (asserts! (is-some kpi-opt) ERR-NOT-FOUND)
        (asserts! (is-some org-opt) ERR-NOT-FOUND)
        (asserts! (get active (unwrap-panic kpi-opt)) ERR-INACTIVE)
        (asserts! (get active (unwrap-panic org-opt)) ERR-INACTIVE)
        (asserts! (> (len period) u0) ERR-INVALID-INPUT)
        (asserts! (>= value (get min (unwrap-panic kpi-opt))) ERR-OUT-OF-RANGE)
        (asserts! (<= value (get max (unwrap-panic kpi-opt))) ERR-OUT-OF-RANGE)
        
        ;; Store measurement
        (map-set measurements 
            { org: tx-sender, kpi-id: kpi-id, period: period }
            { value: value, notes: notes, ts: stacks-block-height, submitted-by: tx-sender }
        )
        
        ;; Update aggregates only if it's a new measurement
        (if (is-none existing-measurement)
            (begin
                (update-global-aggregate kpi-id value)
                (update-org-aggregate tx-sender kpi-id value)
            )
            (begin
                ;; Update aggregates by removing old value and adding new one
                (let ((old-value (get value (unwrap-panic existing-measurement))))
                    (update-global-aggregate-replace kpi-id old-value value)
                    (update-org-aggregate-replace tx-sender kpi-id old-value value)
                )
            )
        )
        
        (ok true)
    )
)

;; Verifier functions
(define-public (attest-measurement (org principal) (kpi-id uint) (period (string-ascii 16)) (ok-status bool) (notes (string-ascii 256)))
    (let 
        (
            (verifier-opt (map-get? verifiers { principal: tx-sender }))
            (measurement-opt (map-get? measurements { org: org, kpi-id: kpi-id, period: period }))
        )
        (asserts! (is-some verifier-opt) ERR-NOT-AUTHORIZED)
        (asserts! (get active (unwrap-panic verifier-opt)) ERR-INACTIVE)
        (asserts! (is-some measurement-opt) ERR-NOT-FOUND)
        
        (map-set attestations 
            { org: org, kpi-id: kpi-id, period: period, verifier: tx-sender }
            { ok: ok-status, notes: notes, ts: stacks-block-height }
        )
        (ok true)
    )
)

;; read only functions

(define-read-only (get-owner)
    (var-get owner)
)

(define-read-only (get-kpi (kpi-id uint))
    (map-get? kpis { id: kpi-id })
)

(define-read-only (get-org (org principal))
    (map-get? orgs { org: org })
)

(define-read-only (get-measurement (org principal) (kpi-id uint) (period (string-ascii 16)))
    (map-get? measurements { org: org, kpi-id: kpi-id, period: period })
)

(define-read-only (get-attestation (org principal) (kpi-id uint) (period (string-ascii 16)) (verifier principal))
    (map-get? attestations { org: org, kpi-id: kpi-id, period: period, verifier: verifier })
)

(define-read-only (get-aggregate (kpi-id uint))
    (map-get? aggregates { kpi-id: kpi-id })
)

(define-read-only (get-org-aggregate (org principal) (kpi-id uint))
    (map-get? aggregates-by-org { org: org, kpi-id: kpi-id })
)

(define-read-only (is-verifier (principal principal))
    (match (map-get? verifiers { principal: principal })
        verifier (get active verifier)
        false
    )
)

(define-read-only (get-kpi-count)
    (var-get kpi-seq)
)

(define-read-only (calculate-average (kpi-id uint))
    (match (map-get? aggregates { kpi-id: kpi-id })
        agg (if (> (get count agg) u0)
                 (some (/ (get sum agg) (to-int (get count agg))))
                 none)
        none
    )
)

(define-read-only (calculate-org-average (org principal) (kpi-id uint))
    (match (map-get? aggregates-by-org { org: org, kpi-id: kpi-id })
        agg (if (> (get count agg) u0)
                 (some (/ (get sum agg) (to-int (get count agg))))
                 none)
        none
    )
)

;; private functions

(define-private (update-global-aggregate (kpi-id uint) (value int))
    (let ((current-agg (default-to { count: u0, sum: 0, min: value, max: value } (map-get? aggregates { kpi-id: kpi-id }))))
        (map-set aggregates { kpi-id: kpi-id }
            {
                count: (+ (get count current-agg) u1),
                sum: (+ (get sum current-agg) value),
                min: (if (< value (get min current-agg)) value (get min current-agg)),
                max: (if (> value (get max current-agg)) value (get max current-agg))
            }
        )
    )
)

(define-private (update-org-aggregate (org principal) (kpi-id uint) (value int))
    (let ((current-agg (default-to { count: u0, sum: 0, min: value, max: value } (map-get? aggregates-by-org { org: org, kpi-id: kpi-id }))))
        (map-set aggregates-by-org { org: org, kpi-id: kpi-id }
            {
                count: (+ (get count current-agg) u1),
                sum: (+ (get sum current-agg) value),
                min: (if (< value (get min current-agg)) value (get min current-agg)),
                max: (if (> value (get max current-agg)) value (get max current-agg))
            }
        )
    )
)

(define-private (update-global-aggregate-replace (kpi-id uint) (old-value int) (new-value int))
    (let ((current-agg (unwrap-panic (map-get? aggregates { kpi-id: kpi-id }))))
        (map-set aggregates { kpi-id: kpi-id }
            {
                count: (get count current-agg),
                sum: (+ (- (get sum current-agg) old-value) new-value),
                min: (get min current-agg), ;; Simplified: not recalculating min/max
                max: (get max current-agg)
            }
        )
    )
)

(define-private (update-org-aggregate-replace (org principal) (kpi-id uint) (old-value int) (new-value int))
    (let ((current-agg (unwrap-panic (map-get? aggregates-by-org { org: org, kpi-id: kpi-id }))))
        (map-set aggregates-by-org { org: org, kpi-id: kpi-id }
            {
                count: (get count current-agg),
                sum: (+ (- (get sum current-agg) old-value) new-value),
                min: (get min current-agg), ;; Simplified: not recalculating min/max
                max: (get max current-agg)
            }
        )
    )
)
