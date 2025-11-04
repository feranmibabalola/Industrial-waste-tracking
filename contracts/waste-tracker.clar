;; Waste Tracker Contract
;; Manages industrial hazardous waste tracking from generation through disposal
;; with transportation monitoring and regulatory compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-not-verified (err u105))
(define-constant err-capacity-exceeded (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-invalid-hazard-class (err u108))
(define-constant err-permit-expired (err u109))

;; Facility Types
(define-constant type-generator u1)
(define-constant type-transporter u2)
(define-constant type-disposal u3)

;; Waste Status
(define-constant status-generated u1)
(define-constant status-in-transit u2)
(define-constant status-received u3)
(define-constant status-disposed u4)

;; Hazard Classes (DOT classification)
(define-constant hazard-explosive u1)
(define-constant hazard-gas u2)
(define-constant hazard-flammable-liquid u3)
(define-constant hazard-flammable-solid u4)
(define-constant hazard-oxidizer u5)
(define-constant hazard-toxic u6)
(define-constant hazard-radioactive u7)
(define-constant hazard-corrosive u8)
(define-constant hazard-misc u9)

;; Data Variables
(define-data-var facility-id-nonce uint u0)
(define-data-var waste-id-nonce uint u0)
(define-data-var manifest-id-nonce uint u0)
(define-data-var disposal-id-nonce uint u0)

;; Facility Data Structure
(define-map facilities
  { facility-id: uint }
  {
    owner: principal,
    facility-type: uint,
    name-hash: (buff 32),
    location-hash: (buff 32),
    verified: bool,
    active: bool,
    permit-expiry: uint,
    capacity: uint,
    current-load: uint,
    registration-height: uint
  }
)

;; Waste Record Data Structure
(define-map waste-records
  { waste-id: uint }
  {
    generator-id: uint,
    waste-type-hash: (buff 32),
    hazard-class: uint,
    quantity: uint,
    generation-date: uint,
    status: uint,
    current-holder: uint,
    generation-height: uint
  }
)

;; Manifest Data Structure
(define-map manifests
  { manifest-id: uint }
  {
    waste-id: uint,
    generator-id: uint,
    transporter-id: uint,
    destination-id: uint,
    status: uint,
    pickup-date: uint,
    delivery-date: uint,
    created-height: uint
  }
)

;; Disposal Record Data Structure
(define-map disposals
  { disposal-id: uint }
  {
    waste-id: uint,
    facility-id: uint,
    treatment-method-hash: (buff 32),
    disposal-date: uint,
    certificate-hash: (buff 32),
    recorded-height: uint
  }
)

;; Facility lookup by principal
(define-map facility-principals
  { owner: principal }
  { facility-id: uint }
)

;; Admin list
(define-map admins
  { admin: principal }
  { authorized: bool }
)

;; Initialize contract owner as admin
(map-set admins { admin: contract-owner } { authorized: true })

;; Read-only functions

(define-read-only (get-facility (facility-id uint))
  (map-get? facilities { facility-id: facility-id })
)

(define-read-only (get-facility-by-principal (owner principal))
  (match (map-get? facility-principals { owner: owner })
    facility-data (map-get? facilities { facility-id: (get facility-id facility-data) })
    none
  )
)

(define-read-only (get-waste-record (waste-id uint))
  (map-get? waste-records { waste-id: waste-id })
)

(define-read-only (get-manifest (manifest-id uint))
  (map-get? manifests { manifest-id: manifest-id })
)

(define-read-only (get-disposal (disposal-id uint))
  (map-get? disposals { disposal-id: disposal-id })
)

(define-read-only (is-admin (address principal))
  (default-to false (get authorized (map-get? admins { admin: address })))
)

(define-read-only (check-capacity-available (facility-id uint))
  (match (map-get? facilities { facility-id: facility-id })
    facility
      (ok (- (get capacity facility) (get current-load facility)))
    (err err-not-found)
  )
)

(define-read-only (verify-permit-valid (facility-id uint))
  (match (map-get? facilities { facility-id: facility-id })
    facility
      (ok (> (get permit-expiry facility) block-height))
    (err err-not-found)
  )
)

;; Public functions

;; Facility Management

(define-public (register-facility (facility-type uint) (name-hash (buff 32)) (location-hash (buff 32)) (capacity uint) (permit-expiry uint))
  (let
    (
      (new-facility-id (+ (var-get facility-id-nonce) u1))
    )
    (asserts! (is-none (map-get? facility-principals { owner: tx-sender })) err-already-exists)
    (asserts! (and (>= facility-type type-generator) (<= facility-type type-disposal)) err-invalid-input)
    (asserts! (> capacity u0) err-invalid-input)
    (asserts! (> permit-expiry block-height) err-permit-expired)
    
    (map-set facilities
      { facility-id: new-facility-id }
      {
        owner: tx-sender,
        facility-type: facility-type,
        name-hash: name-hash,
        location-hash: location-hash,
        verified: false,
        active: false,
        permit-expiry: permit-expiry,
        capacity: capacity,
        current-load: u0,
        registration-height: block-height
      }
    )
    
    (map-set facility-principals
      { owner: tx-sender }
      { facility-id: new-facility-id }
    )
    
    (var-set facility-id-nonce new-facility-id)
    (ok new-facility-id)
  )
)

(define-public (verify-facility (facility-id uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-owner-only)
    (asserts! (not (get verified facility)) err-already-exists)
    
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { verified: true, active: true })
    )
    (ok true)
  )
)

(define-public (update-facility-status (facility-id uint) (active bool))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-not-found))
    )
    (asserts! (or (is-eq tx-sender (get owner facility)) (is-admin tx-sender)) err-unauthorized)
    (asserts! (get verified facility) err-not-verified)
    
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { active: active })
    )
    (ok true)
  )
)

;; Waste Generation & Tracking

(define-public (generate-waste (waste-type-hash (buff 32)) (hazard-class uint) (quantity uint) (generation-date uint))
  (let
    (
      (facility-info (unwrap! (map-get? facility-principals { owner: tx-sender }) err-not-found))
      (facility (unwrap! (map-get? facilities { facility-id: (get facility-id facility-info) }) err-not-found))
      (new-waste-id (+ (var-get waste-id-nonce) u1))
    )
    (asserts! (get verified facility) err-not-verified)
    (asserts! (get active facility) err-not-verified)
    (asserts! (is-eq (get facility-type facility) type-generator) err-unauthorized)
    (asserts! (and (>= hazard-class hazard-explosive) (<= hazard-class hazard-misc)) err-invalid-hazard-class)
    (asserts! (> quantity u0) err-invalid-input)
    
    (map-set waste-records
      { waste-id: new-waste-id }
      {
        generator-id: (get facility-id facility-info),
        waste-type-hash: waste-type-hash,
        hazard-class: hazard-class,
        quantity: quantity,
        generation-date: generation-date,
        status: status-generated,
        current-holder: (get facility-id facility-info),
        generation-height: block-height
      }
    )
    
    (var-set waste-id-nonce new-waste-id)
    (ok new-waste-id)
  )
)

(define-public (create-manifest (waste-id uint) (transporter-id uint) (destination-id uint) (pickup-date uint))
  (let
    (
      (waste (unwrap! (map-get? waste-records { waste-id: waste-id }) err-not-found))
      (generator (unwrap! (map-get? facilities { facility-id: (get generator-id waste) }) err-not-found))
      (transporter (unwrap! (map-get? facilities { facility-id: transporter-id }) err-not-found))
      (destination (unwrap! (map-get? facilities { facility-id: destination-id }) err-not-found))
      (new-manifest-id (+ (var-get manifest-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get owner generator)) err-unauthorized)
    (asserts! (is-eq (get status waste) status-generated) err-invalid-status)
    (asserts! (is-eq (get facility-type transporter) type-transporter) err-invalid-input)
    (asserts! (is-eq (get facility-type destination) type-disposal) err-invalid-input)
    (asserts! (get verified transporter) err-not-verified)
    (asserts! (get active transporter) err-not-verified)
    (asserts! (get verified destination) err-not-verified)
    (asserts! (get active destination) err-not-verified)
    (asserts! (>= (get capacity destination) (+ (get current-load destination) (get quantity waste))) err-capacity-exceeded)
    
    (map-set manifests
      { manifest-id: new-manifest-id }
      {
        waste-id: waste-id,
        generator-id: (get generator-id waste),
        transporter-id: transporter-id,
        destination-id: destination-id,
        status: status-generated,
        pickup-date: pickup-date,
        delivery-date: u0,
        created-height: block-height
      }
    )
    
    (var-set manifest-id-nonce new-manifest-id)
    (ok new-manifest-id)
  )
)

(define-public (update-transport-status (manifest-id uint) (new-status uint))
  (let
    (
      (manifest (unwrap! (map-get? manifests { manifest-id: manifest-id }) err-not-found))
      (transporter (unwrap! (map-get? facilities { facility-id: (get transporter-id manifest) }) err-not-found))
      (waste (unwrap! (map-get? waste-records { waste-id: (get waste-id manifest) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner transporter)) err-unauthorized)
    (asserts! (and (>= new-status status-in-transit) (<= new-status status-received)) err-invalid-status)
    
    (map-set manifests
      { manifest-id: manifest-id }
      (merge manifest { status: new-status })
    )
    
    (map-set waste-records
      { waste-id: (get waste-id manifest) }
      (merge waste { 
        status: new-status,
        current-holder: (if (is-eq new-status status-in-transit) 
          (get transporter-id manifest)
          (if (is-eq new-status status-received)
            (get destination-id manifest)
            (get current-holder waste)
          )
        )
      })
    )
    
    (ok true)
  )
)

(define-public (confirm-receipt (manifest-id uint))
  (let
    (
      (manifest (unwrap! (map-get? manifests { manifest-id: manifest-id }) err-not-found))
      (destination (unwrap! (map-get? facilities { facility-id: (get destination-id manifest) }) err-not-found))
      (waste (unwrap! (map-get? waste-records { waste-id: (get waste-id manifest) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner destination)) err-unauthorized)
    (asserts! (is-eq (get status manifest) status-in-transit) err-invalid-status)
    
    (map-set manifests
      { manifest-id: manifest-id }
      (merge manifest { 
        status: status-received,
        delivery-date: block-height
      })
    )
    
    (map-set waste-records
      { waste-id: (get waste-id manifest) }
      (merge waste { 
        status: status-received,
        current-holder: (get destination-id manifest)
      })
    )
    
    (map-set facilities
      { facility-id: (get destination-id manifest) }
      (merge destination { 
        current-load: (+ (get current-load destination) (get quantity waste))
      })
    )
    
    (ok true)
  )
)

(define-public (record-disposal (waste-id uint) (treatment-method-hash (buff 32)) (disposal-date uint) (certificate-hash (buff 32)))
  (let
    (
      (waste (unwrap! (map-get? waste-records { waste-id: waste-id }) err-not-found))
      (facility (unwrap! (map-get? facilities { facility-id: (get current-holder waste) }) err-not-found))
      (new-disposal-id (+ (var-get disposal-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender (get owner facility)) err-unauthorized)
    (asserts! (is-eq (get status waste) status-received) err-invalid-status)
    (asserts! (is-eq (get facility-type facility) type-disposal) err-unauthorized)
    
    (map-set disposals
      { disposal-id: new-disposal-id }
      {
        waste-id: waste-id,
        facility-id: (get current-holder waste),
        treatment-method-hash: treatment-method-hash,
        disposal-date: disposal-date,
        certificate-hash: certificate-hash,
        recorded-height: block-height
      }
    )
    
    (map-set waste-records
      { waste-id: waste-id }
      (merge waste { status: status-disposed })
    )
    
    (map-set facilities
      { facility-id: (get current-holder waste) }
      (merge facility { 
        current-load: (- (get current-load facility) (get quantity waste))
      })
    )
    
    (var-set disposal-id-nonce new-disposal-id)
    (ok new-disposal-id)
  )
)

;; Admin functions

(define-public (add-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set admins { admin: new-admin } { authorized: true }))
  )
)

(define-public (remove-admin (admin-to-remove principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (is-eq admin-to-remove contract-owner)) err-unauthorized)
    (ok (map-set admins { admin: admin-to-remove } { authorized: false }))
  )
)


;; title: waste-tracker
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

