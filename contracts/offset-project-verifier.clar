;; offset-project-verifier.clar
;; A contract to verify and manage carbon offset projects and credits

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u2000))
(define-constant ERR_INVALID_AMOUNT (err u2001))
(define-constant ERR_NOT_FOUND (err u2002))
(define-constant ERR_ALREADY_EXISTS (err u2003))
(define-constant ERR_PROJECT_NOT_VERIFIED (err u2004))
(define-constant ERR_INSUFFICIENT_CREDITS (err u2005))
(define-constant ERR_PROJECT_EXPIRED (err u2006))
(define-constant ERR_INVALID_PROJECT_TYPE (err u2007))

;; Project verification status
(define-constant STATUS_PENDING u1)
(define-constant STATUS_VERIFIED u2)
(define-constant STATUS_REJECTED u3)
(define-constant STATUS_EXPIRED u4)

;; Project types
(define-constant PROJECT_REFORESTATION u1)
(define-constant PROJECT_RENEWABLE_ENERGY u2)
(define-constant PROJECT_METHANE_CAPTURE u3)
(define-constant PROJECT_CONSERVATION u4)
(define-constant PROJECT_SUSTAINABLE_AGRICULTURE u5)

;; Contract owner for admin functions
(define-data-var contract-owner principal tx-sender)

;; List of authorized verifiers
(define-map authorized-verifiers principal bool)

;; Projects data
;; Structure: project-id -> (name, description, owner, verifier, status, total-credits, available-credits, price-per-credit, location, project-type, expiry)
(define-map projects
  uint
  {
    name: (string-utf8 50),
    description: (string-utf8 500),
    owner: principal,
    verifier: (optional principal),
    status: uint,
    total-credits: uint,
    available-credits: uint,
    price-per-credit: uint,
    location: (string-utf8 50),
    project-type: uint,
    expiry: uint
  }
)

;; User offset credits
;; Structure: user -> credits
(define-map user-credits principal uint)

;; Project credit purchase history
;; Structure: (user, purchase-id) -> (project-id, amount, timestamp)
(define-map credit-purchases
  { user: principal, purchase-id: uint }
  { project-id: uint, amount: uint, timestamp: uint }
)

;; Counters for IDs
(define-data-var project-id-counter uint u0)
(define-data-var purchase-id-counter uint u0)

;; Read-only functions

;; Get project details
(define-read-only (get-project-details (project-id uint))
  (map-get? projects project-id)
)

;; Get user's offset credits
(define-read-only (get-user-credits (user principal))
  (default-to u0 (map-get? user-credits user))
)

;; Get purchase details
(define-read-only (get-purchase-details (user principal) (purchase-id uint))
  (map-get? credit-purchases { user: user, purchase-id: purchase-id })
)

;; Check if a principal is an authorized verifier
(define-read-only (is-authorized-verifier (verifier principal))
  (default-to false (map-get? authorized-verifiers verifier))
)

;; Public functions

;; Register a new offset project
(define-public (register-project 
  (name (string-utf8 50)) 
  (description (string-utf8 500)) 
  (total-credits uint) 
  (price-per-credit uint) 
  (location (string-utf8 50))
  (project-type uint)
  (expiry uint)
)
  (let
    (
      (user tx-sender)
      (next-project-id (+ (var-get project-id-counter) u1))
    )
    ;; Validate inputs
    (asserts! (> total-credits u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-credit u0) ERR_INVALID_AMOUNT)
    (asserts! (> expiry burn-block-height) ERR_PROJECT_EXPIRED)
    (asserts! (and (>= project-type u1) (<= project-type u5)) ERR_INVALID_PROJECT_TYPE)
    
    ;; Store the project details
    (map-set projects
      next-project-id
      {
        name: name,
        description: description,
        owner: user,
        verifier: none,
        status: STATUS_PENDING,
        total-credits: total-credits,
        available-credits: total-credits,
        price-per-credit: price-per-credit,
        location: location,
        project-type: project-type,
        expiry: expiry
      }
    )
    
    ;; Update the project ID counter
    (var-set project-id-counter next-project-id)
    
    ;; Return the new project ID
    (ok next-project-id)
  )
)

;; Verify a project (can only be called by authorized verifiers)
(define-public (verify-project (project-id uint))
  (let
    (
      (user tx-sender)
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
    )
    ;; Check that the caller is an authorized verifier
    (asserts! (is-authorized-verifier user) ERR_UNAUTHORIZED)
    
    ;; Check that the project is pending verification
    (asserts! (is-eq (get status project) STATUS_PENDING) ERR_ALREADY_EXISTS)
    
    ;; Update the project status to verified
    (map-set projects
      project-id
      (merge project {
        verifier: (some user),
        status: STATUS_VERIFIED
      })
    )
    
    (ok true)
  )
)

;; Purchase carbon offset credits
(define-public (purchase-credits (project-id uint) (amount uint))
  (let
    (
      (user tx-sender)
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
      (available-credits (get available-credits project))
      (price-per-credit (get price-per-credit project))
      (status (get status project))
      (expiry (get expiry project))
      (total-price (* amount price-per-credit))
      (current-user-credits (default-to u0 (map-get? user-credits user)))
      (new-available-credits (- available-credits amount))
      (next-purchase-id (+ (var-get purchase-id-counter) u1))
    )
    ;; Validate the purchase
    (asserts! (is-eq status STATUS_VERIFIED) ERR_PROJECT_NOT_VERIFIED)
    (asserts! (<= amount available-credits) ERR_INSUFFICIENT_CREDITS)
    (asserts! (> expiry burn-block-height) ERR_PROJECT_EXPIRED)
    
    ;; Update the project's available credits
    (map-set projects
      project-id
      (merge project { available-credits: new-available-credits })
    )
    
    ;; Update the user's credits
    (map-set user-credits user (+ current-user-credits amount))
    
    ;; Record the purchase
    (map-set credit-purchases
      { user: user, purchase-id: next-purchase-id }
      { project-id: project-id, amount: amount, timestamp: burn-block-height }
    )
    
    ;; Update the purchase ID counter
    (var-set purchase-id-counter next-purchase-id)
    
    (ok amount)
  )
)

;; Use offset credits
(define-public (use-offset-credits (amount uint))
  (let
    (
      (user tx-sender)
      (current-credits (default-to u0 (map-get? user-credits user)))
    )
    ;; Ensure the user has enough credits
    (asserts! (>= current-credits amount) ERR_INSUFFICIENT_CREDITS)
    
    ;; Update the user's credits
    (map-set user-credits user (- current-credits amount))
    
    (ok amount)
  )
)

;; Admin functions

;; Add or remove authorized verifiers
(define-public (set-authorized-verifier (verifier principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (map-set authorized-verifiers verifier authorized)
    (ok authorized)
  )
)

;; Update a project's status (e.g., mark as expired or rejected)
(define-public (update-project-status (project-id uint) (new-status uint))
  (let
    (
      (user tx-sender)
      (project (unwrap! (map-get? projects project-id) ERR_NOT_FOUND))
    )
    ;; Check that the caller is either the contract owner or an authorized verifier
    (asserts! (or 
               (is-eq user (var-get contract-owner)) 
               (is-authorized-verifier user)
              ) ERR_UNAUTHORIZED)
    
    ;; Update the project status
    (map-set projects
      project-id
      (merge project { status: new-status })
    )
    
    (ok true)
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
