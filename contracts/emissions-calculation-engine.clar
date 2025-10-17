;; emissions-calculation-engine.clar
;; A contract to calculate carbon emissions for various activities and track carbon footprints

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_INVALID_AMOUNT (err u1001))
(define-constant ERR_NOT_FOUND (err u1002))
(define-constant ERR_ALREADY_EXISTS (err u1003))
(define-constant ERR_INVALID_ACTIVITY (err u1004))

;; Define activity types
(define-constant ACTIVITY_ELECTRICITY u1)
(define-constant ACTIVITY_TRANSPORTATION u2)
(define-constant ACTIVITY_FOOD u3)
(define-constant ACTIVITY_PURCHASES u4)
(define-constant ACTIVITY_HOME u5)

;; Define emission factors in grams of CO2 per unit
;; These are example values and would be set based on industry standards
(define-data-var electricity-factor uint u400)  ;; 400g CO2 per kWh
(define-data-var transportation-car-factor uint u200)  ;; 200g CO2 per km
(define-data-var transportation-plane-factor uint u150)  ;; 150g CO2 per passenger-km
(define-data-var food-meat-factor uint u5000)  ;; 5000g CO2 per kg of meat
(define-data-var food-vegetable-factor uint u500)  ;; 500g CO2 per kg of vegetables
(define-data-var purchase-factor uint u100)  ;; 100g CO2 per $

;; Contract owner for admin functions
(define-data-var contract-owner principal tx-sender)

;; Data maps
;; Map to store user footprints (user -> total emissions in grams CO2)
(define-map user-footprints principal uint)

;; Map to store user activity history
;; Structure: (user, activity-id) -> (activity-type, amount, emissions, timestamp)
(define-map user-activities 
  { user: principal, activity-id: uint } 
  { activity-type: uint, amount: uint, emissions: uint, timestamp: uint }
)

;; Counter for activity IDs
(define-data-var activity-id-counter uint u0)

;; Read-only functions

;; Get the current emission factor for a specific activity type
(define-read-only (get-emission-factor (activity-type uint) (subtype uint))
  (if (is-eq activity-type ACTIVITY_ELECTRICITY)
    (var-get electricity-factor)
    (if (is-eq activity-type ACTIVITY_TRANSPORTATION)
      (if (is-eq subtype u1)
        (var-get transportation-car-factor)
        (var-get transportation-plane-factor))
      (if (is-eq activity-type ACTIVITY_FOOD)
        (if (is-eq subtype u1)
          (var-get food-meat-factor)
          (var-get food-vegetable-factor))
        (if (is-eq activity-type ACTIVITY_PURCHASES)
          (var-get purchase-factor)
          u0)))))

;; Get a user's total carbon footprint
(define-read-only (get-user-footprint (user principal))
  (default-to u0 (map-get? user-footprints user)))

;; Get details of a specific user activity
(define-read-only (get-activity-details (user principal) (activity-id uint))
  (map-get? user-activities { user: user, activity-id: activity-id }))

;; Public functions

;; Record a new activity and calculate its emissions
(define-public (record-activity (activity-type uint) (subtype uint) (amount uint))
  (let
    (
      (user tx-sender)
      (emission-factor (get-emission-factor activity-type subtype))
      (emissions (* amount emission-factor))
      (current-footprint (default-to u0 (map-get? user-footprints user)))
      (new-footprint (+ current-footprint emissions))
      (next-activity-id (+ (var-get activity-id-counter) u1))
    )
    ;; Validate inputs
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (asserts! (and (>= activity-type u1) (<= activity-type u5)) ERR_INVALID_ACTIVITY)
    (asserts! (> emission-factor u0) ERR_INVALID_ACTIVITY)
    
    ;; Store the activity details
    (map-set user-activities
      { user: user, activity-id: next-activity-id }
      { activity-type: activity-type, amount: amount, emissions: emissions, timestamp: burn-block-height }
    )
    
    ;; Update the user's total footprint
    (map-set user-footprints user new-footprint)
    
    ;; Update the activity ID counter
    (var-set activity-id-counter next-activity-id)
    
    ;; Return the calculated emissions
    (ok emissions)
  )
)

;; Calculate emissions without recording them (for estimation purposes)
(define-read-only (estimate-emissions (activity-type uint) (subtype uint) (amount uint))
  (if (and (>= activity-type u1) (<= activity-type u5))
    (ok (* amount (get-emission-factor activity-type subtype)))
    ERR_INVALID_ACTIVITY)
)

;; Admin functions

;; Update emission factors (only contract owner can call)
(define-public (update-emission-factor (activity-type uint) (subtype uint) (new-factor uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (> new-factor u0) ERR_INVALID_AMOUNT)
    (asserts! (and (>= activity-type u1) (<= activity-type u5)) ERR_INVALID_ACTIVITY)
    
    ;; Update the appropriate factor based on activity type and subtype
    (if (is-eq activity-type ACTIVITY_ELECTRICITY)
      (var-set electricity-factor new-factor)
      (if (is-eq activity-type ACTIVITY_TRANSPORTATION)
        (if (is-eq subtype u1)
          (var-set transportation-car-factor new-factor)
          (var-set transportation-plane-factor new-factor))
        (if (is-eq activity-type ACTIVITY_FOOD)
          (if (is-eq subtype u1)
            (var-set food-meat-factor new-factor)
            (var-set food-vegetable-factor new-factor))
          (var-set purchase-factor new-factor))))
    
    (ok new-factor)
  )
)

;; Transfer contract ownership
(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; Reset a user's footprint (useful for annual resets)
(define-public (reset-user-footprint (user principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (map-set user-footprints user u0)
    (ok true)
  )
)
