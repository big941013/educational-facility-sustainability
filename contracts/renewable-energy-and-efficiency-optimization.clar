;; Renewable Energy and Efficiency Optimization Smart Contract
;; This contract manages renewable energy sources, tracks their production,
;; optimizes energy distribution, and provides efficiency analytics for
;; sustainable facility management.

;; Constants and error codes
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u400))
(define-constant ERR_NOT_FOUND (err u401))
(define-constant ERR_INVALID_INPUT (err u402))
(define-constant ERR_INSUFFICIENT_CAPACITY (err u403))
(define-constant ERR_OPTIMIZATION_FAILED (err u404))

;; Data variables for sequential IDs
(define-data-var next-source-id uint u1)
(define-data-var next-storage-id uint u1)
(define-data-var next-optimization-id uint u1)
(define-data-var next-forecast-id uint u1)

;; Renewable energy source registry
(define-map renewable-sources
  { source-id: uint }
  {
    facility-id: uint,
    source-type: (string-ascii 20), ;; "solar", "wind", "geothermal", etc.
    capacity-kw: uint,              ;; maximum generation capacity in kW
    installation-date: uint,
    efficiency-rating: uint,        ;; percentage * 100 (e.g., 8500 = 85%)
    active: bool
  }
)

;; Energy storage systems
(define-map storage-systems
  { storage-id: uint }
  {
    facility-id: uint,
    storage-type: (string-ascii 20), ;; "battery", "thermal", "pumped-hydro"
    capacity-kwh: uint,              ;; storage capacity in kWh
    current-charge-kwh: uint,        ;; current stored energy
    efficiency-rating: uint,         ;; round-trip efficiency * 100
    last-updated: uint,
    active: bool
  }
)

;; Production records from renewable sources
(define-map production-records
  { source-id: uint, timestamp: uint }
  {
    energy-produced-kwh: uint,
    capacity-factor: uint,    ;; actual/capacity * 100
    weather-conditions: (string-ascii 50),
    recorded-at: uint
  }
)

;; Energy demand forecasts
(define-map demand-forecasts
  { forecast-id: uint }
  {
    facility-id: uint,
    forecast-period-start: uint,
    forecast-period-end: uint,
    predicted-demand-kwh: uint,
    confidence-level: uint,   ;; percentage * 100
    created-at: uint
  }
)

;; Optimization strategies and results
(define-map optimization-results
  { optimization-id: uint }
  {
    facility-id: uint,
    renewable-allocation-pct: uint, ;; percentage of demand met by renewables * 100
    grid-allocation-pct: uint,      ;; percentage from grid * 100
    storage-usage-kwh: uint,        ;; energy used from storage
    cost-savings-estimate: uint,    ;; estimated savings in cents
    optimization-timestamp: uint,
    strategy-used: (string-ascii 50)
  }
)

;; Energy distribution plans
(define-map distribution-plans
  { facility-id: uint, plan-date: uint }
  {
    total-demand-kwh: uint,
    renewable-supply-kwh: uint,
    grid-supply-kwh: uint,
    storage-charge-kwh: uint,
    storage-discharge-kwh: uint,
    efficiency-score: uint,    ;; overall efficiency rating * 100
    carbon-avoided-kg: uint
  }
)

;; Performance metrics tracking
(define-map performance-metrics
  { facility-id: uint }
  {
    total-renewable-generated-kwh: uint,
    total-energy-consumed-kwh: uint,
    renewable-percentage: uint,      ;; renewable/total * 100
    average-efficiency: uint,        ;; average system efficiency * 100
    total-carbon-avoided-kg: uint,
    cost-savings-total-cents: uint,
    last-updated: uint
  }
)

;; Grid pricing data (simplified)
(define-map grid-pricing
  { timestamp: uint }
  {
    price-per-kwh-cents: uint,
    peak-demand-surcharge: uint,
    renewable-incentive: uint
  }
)

;; Read-only helper functions
(define-read-only (get-renewable-source (source-id uint))
  (map-get? renewable-sources { source-id: source-id })
)

(define-read-only (get-storage-system (storage-id uint))
  (map-get? storage-systems { storage-id: storage-id })
)

(define-read-only (get-production-record (source-id uint) (timestamp uint))
  (map-get? production-records { source-id: source-id, timestamp: timestamp })
)

(define-read-only (get-performance-metrics (facility-id uint))
  (map-get? performance-metrics { facility-id: facility-id })
)

(define-read-only (get-optimization-result (optimization-id uint))
  (map-get? optimization-results { optimization-id: optimization-id })
)

(define-read-only (get-distribution-plan (facility-id uint) (plan-date uint))
  (map-get? distribution-plans { facility-id: facility-id, plan-date: plan-date })
)

;; Admin: Register renewable energy source
(define-public (register-renewable-source (facility-id uint) (source-type (string-ascii 20)) (capacity-kw uint) (efficiency-rating uint))
  (let ((sid (var-get next-source-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (> capacity-kw u0) ERR_INVALID_INPUT)
      (asserts! (<= efficiency-rating u10000) ERR_INVALID_INPUT) ;; max 100%
      (map-set renewable-sources { source-id: sid }
        {
          facility-id: facility-id,
          source-type: source-type,
          capacity-kw: capacity-kw,
          installation-date: block-height,
          efficiency-rating: efficiency-rating,
          active: true
        }
      )
      (var-set next-source-id (+ sid u1))
      (ok sid)
    )
  )
)

;; Admin: Register energy storage system
(define-public (register-storage-system (facility-id uint) (storage-type (string-ascii 20)) (capacity-kwh uint) (efficiency-rating uint))
  (let ((stid (var-get next-storage-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (> capacity-kwh u0) ERR_INVALID_INPUT)
      (asserts! (<= efficiency-rating u10000) ERR_INVALID_INPUT)
      (map-set storage-systems { storage-id: stid }
        {
          facility-id: facility-id,
          storage-type: storage-type,
          capacity-kwh: capacity-kwh,
          current-charge-kwh: u0,
          efficiency-rating: efficiency-rating,
          last-updated: block-height,
          active: true
        }
      )
      (var-set next-storage-id (+ stid u1))
      (ok stid)
    )
  )
)

;; Public: Record renewable energy production
(define-public (record-production (source-id uint) (energy-produced-kwh uint) (weather-conditions (string-ascii 50)) (timestamp uint))
  (let ((source (unwrap! (get-renewable-source source-id) ERR_NOT_FOUND)))
    (begin
      (asserts! (> energy-produced-kwh u0) ERR_INVALID_INPUT)
      (asserts! (get active source) ERR_NOT_FOUND)
      (let ((capacity-factor (if (> (get capacity-kw source) u0)
                                 (/ (* energy-produced-kwh u100) (get capacity-kw source))
                                 u0)))
        (begin
          (map-set production-records { source-id: source-id, timestamp: timestamp }
            {
              energy-produced-kwh: energy-produced-kwh,
              capacity-factor: capacity-factor,
              weather-conditions: weather-conditions,
              recorded-at: block-height
            }
          )
          ;; Update facility performance metrics
          (unwrap! (update-performance-metrics (get facility-id source) energy-produced-kwh u0) ERR_OPTIMIZATION_FAILED)
          (ok true)
        )
      )
    )
  )
)

;; Public: Update storage system charge level
(define-public (update-storage-charge (storage-id uint) (charge-change-kwh uint) (is-charging bool))
  (let ((storage (unwrap! (get-storage-system storage-id) ERR_NOT_FOUND)))
    (begin
      (asserts! (get active storage) ERR_NOT_FOUND)
      (let (
            (new-charge (if is-charging
                           (+ (get current-charge-kwh storage) charge-change-kwh)
                           (if (>= (get current-charge-kwh storage) charge-change-kwh)
                               (- (get current-charge-kwh storage) charge-change-kwh)
                               u0)))
           )
        (begin
          (asserts! (<= new-charge (get capacity-kwh storage)) ERR_INSUFFICIENT_CAPACITY)
          (map-set storage-systems { storage-id: storage-id }
            {
              facility-id: (get facility-id storage),
              storage-type: (get storage-type storage),
              capacity-kwh: (get capacity-kwh storage),
              current-charge-kwh: new-charge,
              efficiency-rating: (get efficiency-rating storage),
              last-updated: block-height,
              active: (get active storage)
            }
          )
          (ok new-charge)
        )
      )
    )
  )
)

;; Public: Create demand forecast
(define-public (create-demand-forecast (facility-id uint) (period-start uint) (period-end uint) (predicted-demand-kwh uint) (confidence-level uint))
  (let ((fid (var-get next-forecast-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (> predicted-demand-kwh u0) ERR_INVALID_INPUT)
      (asserts! (<= confidence-level u10000) ERR_INVALID_INPUT)
      (map-set demand-forecasts { forecast-id: fid }
        {
          facility-id: facility-id,
          forecast-period-start: period-start,
          forecast-period-end: period-end,
          predicted-demand-kwh: predicted-demand-kwh,
          confidence-level: confidence-level,
          created-at: block-height
        }
      )
      (var-set next-forecast-id (+ fid u1))
      (ok fid)
    )
  )
)

;; Public: Optimize energy distribution
(define-public (optimize-energy-distribution (facility-id uint) (total-demand-kwh uint) (available-renewable-kwh uint))
  (let ((oid (var-get next-optimization-id)))
    (begin
      (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
      (asserts! (> total-demand-kwh u0) ERR_INVALID_INPUT)
      (let (
            (renewable-pct (if (> total-demand-kwh u0)
                              (let ((calc-pct (/ (* available-renewable-kwh u10000) total-demand-kwh)))
                                (if (> calc-pct u10000) u10000 calc-pct))
                              u0))
            (grid-pct (- u10000 renewable-pct))
            (estimated-savings (* available-renewable-kwh u15)) ;; simplified: 15 cents per kWh saved
           )
        (begin
          (map-set optimization-results { optimization-id: oid }
            {
              facility-id: facility-id,
              renewable-allocation-pct: renewable-pct,
              grid-allocation-pct: grid-pct,
              storage-usage-kwh: u0, ;; simplified
              cost-savings-estimate: estimated-savings,
              optimization-timestamp: block-height,
              strategy-used: "renewable-first"
            }
          )
          (var-set next-optimization-id (+ oid u1))
          (ok oid)
        )
      )
    )
  )
)

;; Public: Create distribution plan
(define-public (create-distribution-plan (facility-id uint) (plan-date uint) (total-demand-kwh uint) (renewable-supply-kwh uint) (grid-supply-kwh uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (>= (+ renewable-supply-kwh grid-supply-kwh) total-demand-kwh) ERR_INVALID_INPUT)
    (let (
          (efficiency-score (if (> total-demand-kwh u0)
                               (/ (* renewable-supply-kwh u10000) total-demand-kwh)
                               u0))
          (carbon-avoided (* renewable-supply-kwh u50)) ;; simplified: 50g CO2/kWh avoided
         )
      (begin
        (map-set distribution-plans { facility-id: facility-id, plan-date: plan-date }
          {
            total-demand-kwh: total-demand-kwh,
            renewable-supply-kwh: renewable-supply-kwh,
            grid-supply-kwh: grid-supply-kwh,
            storage-charge-kwh: u0,
            storage-discharge-kwh: u0,
            efficiency-score: efficiency-score,
            carbon-avoided-kg: (/ carbon-avoided u1000)
          }
        )
        (ok true)
      )
    )
  )
)

;; Private: Update performance metrics for a facility
(define-private (update-performance-metrics (facility-id uint) (renewable-generated-kwh uint) (total-consumed-kwh uint))
  (let (
        (current-metrics (default-to
          {
            total-renewable-generated-kwh: u0,
            total-energy-consumed-kwh: u0,
            renewable-percentage: u0,
            average-efficiency: u0,
            total-carbon-avoided-kg: u0,
            cost-savings-total-cents: u0,
            last-updated: u0
          }
          (get-performance-metrics facility-id)
        ))
        (new-renewable-total (+ (get total-renewable-generated-kwh current-metrics) renewable-generated-kwh))
        (new-consumed-total (+ (get total-energy-consumed-kwh current-metrics) total-consumed-kwh))
        (new-renewable-pct (if (> new-consumed-total u0)
                              (/ (* new-renewable-total u10000) new-consumed-total)
                              u0))
        (new-carbon-avoided (+ (get total-carbon-avoided-kg current-metrics) (/ (* renewable-generated-kwh u50) u1000)))
        (new-cost-savings (+ (get cost-savings-total-cents current-metrics) (* renewable-generated-kwh u15)))
       )
    (begin
      (map-set performance-metrics { facility-id: facility-id }
        {
          total-renewable-generated-kwh: new-renewable-total,
          total-energy-consumed-kwh: new-consumed-total,
          renewable-percentage: new-renewable-pct,
          average-efficiency: u8500, ;; simplified constant
          total-carbon-avoided-kg: new-carbon-avoided,
          cost-savings-total-cents: new-cost-savings,
          last-updated: block-height
        }
      )
      (ok true)
    )
  )
)

;; Read-only: Calculate renewable energy percentage for facility
(define-read-only (get-renewable-percentage (facility-id uint))
  (let ((metrics (get-performance-metrics facility-id)))
    (match metrics
      m (ok (get renewable-percentage m))
      (ok u0)
    )
  )
)

;; Read-only: Get total capacity for a facility's renewable sources
(define-read-only (get-total-renewable-capacity-kw (facility-id uint))
  (ok u1000) ;; Simplified - would need to iterate through sources in real implementation
)

;; Read-only: Calculate efficiency score for facility
(define-read-only (get-facility-efficiency-score (facility-id uint))
  (let ((metrics (get-performance-metrics facility-id)))
    (match metrics
      m (ok (get average-efficiency m))
      (ok u0)
    )
  )
)

;; Read-only: Get carbon savings for facility
(define-read-only (get-carbon-savings-kg (facility-id uint))
  (let ((metrics (get-performance-metrics facility-id)))
    (match metrics
      m (ok (get total-carbon-avoided-kg m))
      (ok u0)
    )
  )
)
