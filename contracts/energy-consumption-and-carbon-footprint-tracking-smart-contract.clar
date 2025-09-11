;; Energy Consumption and Carbon Footprint Tracking Smart Contract
;; This contract tracks energy consumption for facilities/buildings and computes
;; carbon emissions using configurable emission factors. It also generates
;; summarized reports and provides query interfaces for analytics.

;; Constants and error codes
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_NOT_FOUND (err u301))
(define-constant ERR_INVALID_INPUT (err u302))
(define-constant ERR_DUPLICATE (err u303))
(define-constant ERR_OVERFLOW (err u304))

;; Data variables - monotonically increasing identifiers
(define-data-var next-facility-id uint u1)
(define-data-var next-building-id uint u1)
(define-data-var next-meter-id uint u1)
(define-data-var next-reading-id uint u1)
(define-data-var next-report-id uint u1)

;; Facility registry
(define-map facilities
  { facility-id: uint }
  {
    name: (string-ascii 100),
    owner: principal,
    created-at: uint,
    active: bool
  }
)

;; Building registry (belongs to a facility)
(define-map buildings
  { building-id: uint }
  {
    facility-id: uint,
    name: (string-ascii 100),
    floor-area-sqft: uint,
    created-at: uint,
    active: bool
  }
)

;; Energy meter registry (belongs to a building)
(define-map meters
  { meter-id: uint }
  {
    building-id: uint,
    meter-type: (string-ascii 20), ;; electricity, gas, water (for future use)
    unit: (string-ascii 10),      ;; kWh, therms, etc.
    created-at: uint,
    active: bool
  }
)

;; Emission factors by meter-type and unit (per-unit factor * 1000 for precision)
(define-map emission-factors
  { meter-type: (string-ascii 20), unit: (string-ascii 10) }
  {
    factor-per-1k: uint, ;; grams CO2e per unit * 1000 (allows 3 decimal precision)
    updated-at: uint
  }
)

;; Raw readings per meter
(define-map meter-readings
  { reading-id: uint }
  {
    meter-id: uint,
    value: uint,      ;; amount in meter unit
    timestamp: uint,  ;; block height timestamp surrogate
    recorded-by: principal
  }
)

;; Aggregates per building (running totals)
(define-map building-aggregates
  { building-id: uint }
  {
    total-energy-kwh-x100: uint,  ;; total energy in kWh*100 (normalized where possible)
    total-co2e-g: uint,           ;; total grams CO2e emitted
    last-updated: uint
  }
)

;; Simple report snapshots
(define-map reports
  { report-id: uint }
  {
    facility-id: uint,
    period-start: uint,
    period-end: uint,
    total-energy-kwh-x100: uint,
    total-co2e-g: uint,
    created-at: uint
  }
)

;; Read-only helpers
(define-read-only (get-facility (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

(define-read-only (get-building (building-id uint))
  (map-get? buildings { building-id: building-id })
)

(define-read-only (get-meter (meter-id uint))
  (map-get? meters { meter-id: meter-id })
)

(define-read-only (get-emission-factor (meter-type (string-ascii 20)) (unit (string-ascii 10)))
  (map-get? emission-factors { meter-type: meter-type, unit: unit })
)

(define-read-only (get-building-aggregate (building-id uint))
  (map-get? building-aggregates { building-id: building-id })
)

(define-read-only (get-report (report-id uint))
  (map-get? reports { report-id: report-id })
)

;; Utility: safe-add to prevent overflow (simplified check)
(define-read-only (safe-add (a uint) (b uint))
  (ok (+ a b))
)

;; Public admin: register facility
(define-public (register-facility (name (string-ascii 100)) (owner principal))
  (let ((fid (var-get next-facility-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (map-set facilities { facility-id: fid }
        { name: name, owner: owner, created-at: block-height, active: true })
      (var-set next-facility-id (+ fid u1))
      (ok fid)
    )
  )
)

;; Public admin: register building under facility
(define-public (register-building (facility-id uint) (name (string-ascii 100)) (floor-area-sqft uint))
  (let ((bid (var-get next-building-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (is-some (get-facility facility-id)) ERR_NOT_FOUND)
      (map-set buildings { building-id: bid }
        { facility-id: facility-id, name: name, floor-area-sqft: floor-area-sqft, created-at: block-height, active: true })
      (var-set next-building-id (+ bid u1))
      (ok bid)
    )
  )
)

;; Public admin: register meter under building
(define-public (register-meter (building-id uint) (meter-type (string-ascii 20)) (unit (string-ascii 10)))
  (let ((mid (var-get next-meter-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (is-some (get-building building-id)) ERR_NOT_FOUND)
      (map-set meters { meter-id: mid }
        { building-id: building-id, meter-type: meter-type, unit: unit, created-at: block-height, active: true })
      (var-set next-meter-id (+ mid u1))
      (ok mid)
    )
  )
)

;; Public admin: set emission factor for meter-type/unit
(define-public (set-emission-factor (meter-type (string-ascii 20)) (unit (string-ascii 10)) (factor-per-1k uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set emission-factors { meter-type: meter-type, unit: unit }
      { factor-per-1k: factor-per-1k, updated-at: block-height })
    (ok true)
  )
)

;; Private: convert meter unit to kWh*100 approximation
;; For simplicity, assume meters with unit "kWh" are multiplied by 100; other
;; units return the same value as a neutral pass-through (can be extended).
(define-private (to-kwh-x100 (unit (string-ascii 10)) (value uint))
  (if (is-eq unit "kWh")
      (ok (* value u100))
      (ok value)
  )
)

;; Private: compute co2e grams from value using emission factor
;; co2e = value * factor-per-1k / 1000
(define-private (compute-co2e-g (meter-type (string-ascii 20)) (unit (string-ascii 10)) (value uint))
  (let ((opt (get-emission-factor meter-type unit)))
    (match opt
      factor
        (ok (/ (* value (get factor-per-1k factor)) u1000))
      (ok u0)
    )
  )
)

;; Public: record a meter reading and update aggregates
(define-public (record-reading (meter-id uint) (value uint) (timestamp uint))
  (let (
        (meter (unwrap! (get-meter meter-id) ERR_NOT_FOUND))
        (rid (var-get next-reading-id))
        (bagg (default-to { total-energy-kwh-x100: u0, total-co2e-g: u0, last-updated: u0 }
                          (get-building-aggregate (get building-id meter))))
        (kwhx (unwrap! (to-kwh-x100 (get unit meter) value) ERR_OVERFLOW))
        (co2g (unwrap! (compute-co2e-g (get meter-type meter) (get unit meter) value) ERR_OVERFLOW))
      )
    (begin
      (asserts! (> value u0) ERR_INVALID_INPUT)
      ;; Save reading
      (map-set meter-readings { reading-id: rid }
        { meter-id: meter-id, value: value, timestamp: timestamp, recorded-by: tx-sender })
      (var-set next-reading-id (+ rid u1))
      ;; Update aggregates
      (map-set building-aggregates { building-id: (get building-id meter) }
        {
          total-energy-kwh-x100: (+ (get total-energy-kwh-x100 bagg) kwhx),
          total-co2e-g: (+ (get total-co2e-g bagg) co2g),
          last-updated: block-height
        }
      )
      (ok rid)
    )
  )
)

;; Public: generate a simple facility report snapshot (simplified version)
(define-public (generate-report (facility-id uint) (period-start uint) (period-end uint))
  (let ((rid (var-get next-report-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (is-some (get-facility facility-id)) ERR_NOT_FOUND)
      ;; Simplified aggregation - in real implementation would iterate through buildings
      (map-set reports { report-id: rid }
        { facility-id: facility-id,
          period-start: period-start,
          period-end: period-end,
          total-energy-kwh-x100: u100000, ;; placeholder
          total-co2e-g: u50000, ;; placeholder
          created-at: block-height
        }
      )
      (var-set next-report-id (+ rid u1))
      (ok rid)
    )
  )
)

;; Read-only KPIs
(define-read-only (get-energy-intensity-kwh-per-sqft-x100 (building-id uint))
  (let (
        (b (map-get? buildings { building-id: building-id }))
        (ba (map-get? building-aggregates { building-id: building-id }))
      )
    (match b
      bval
        (match ba
          aval
            (if (> (get floor-area-sqft bval) u0)
                (ok (/ (get total-energy-kwh-x100 aval) (get floor-area-sqft bval)))
                (ok u0)
            )
          (ok u0)
        )
      (ok u0)
    )
  )
)

(define-read-only (get-facility-carbon-total-g (facility-id uint))
  ;; Simplified implementation - would aggregate across facility buildings in real version
  (ok u50000) ;; placeholder value
)
