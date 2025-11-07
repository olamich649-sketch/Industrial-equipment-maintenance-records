;; Industrial Equipment Lifecycle Log
;; Tracks machinery maintenance history, compliance, and predictive alerts

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-data (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-not-certified (err u105))
(define-constant err-equipment-inactive (err u106))

;; Maintenance types
(define-constant maintenance-routine u1)
(define-constant maintenance-emergency u2)
(define-constant maintenance-inspection u3)
(define-constant maintenance-repair u4)

;; Equipment status
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-inactive u3)
(define-constant status-decommissioned u4)

;; Data Variables
(define-data-var equipment-counter uint u0)
(define-data-var maintenance-counter uint u0)
(define-data-var alert-counter uint u0)

;; Data Maps

;; Equipment registry
(define-map equipment
    uint
    {
        owner: principal,
        equipment-id: (string-ascii 64),
        model: (string-ascii 128),
        manufacturer: (string-ascii 128),
        installation-date: uint,
        operating-hours: uint,
        status: uint,
        last-maintenance: uint,
        commissioning-notes: (string-ascii 512),
        active: bool
    }
)

;; Maintenance records
(define-map maintenance-log
    uint
    {
        equipment-id: uint,
        technician: principal,
        maintenance-type: uint,
        description: (string-ascii 512),
        parts-replaced: (string-ascii 256),
        hours-at-service: uint,
        cost: uint,
        timestamp: uint,
        next-service-hours: uint
    }
)

;; Certified technicians
(define-map technicians
    principal
    {
        name: (string-ascii 128),
        certification-id: (string-ascii 64),
        specialization: (string-ascii 128),
        certified: bool,
        services-completed: uint,
        rating: uint
    }
)

;; Maintenance alerts
(define-map alerts
    uint
    {
        equipment-id: uint,
        alert-type: (string-ascii 64),
        description: (string-ascii 256),
        priority: uint,
        created-at: uint,
        acknowledged: bool,
        acknowledged-by: (optional principal),
        resolved: bool
    }
)

;; Compliance certifications
(define-map compliance-records
    {equipment-id: uint, cert-type: (string-ascii 32)}
    {
        issuer: principal,
        issue-date: uint,
        expiry-date: uint,
        certificate-hash: (string-ascii 128),
        valid: bool
    }
)

;; Equipment maintenance history lookup
(define-map equipment-maintenance
    uint
    (list 50 uint)
)

;; Owner equipment lookup
(define-map owner-equipment
    principal
    (list 100 uint)
)

;; Read-only functions

(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment equipment-id)
)

(define-read-only (get-maintenance-record (maintenance-id uint))
    (map-get? maintenance-log maintenance-id)
)

(define-read-only (get-technician (technician principal))
    (map-get? technicians technician)
)

(define-read-only (get-alert (alert-id uint))
    (map-get? alerts alert-id)
)

(define-read-only (get-compliance (equipment-id uint) (cert-type (string-ascii 32)))
    (map-get? compliance-records {equipment-id: equipment-id, cert-type: cert-type})
)

(define-read-only (get-equipment-maintenance-history (equipment-id uint))
    (default-to (list) (map-get? equipment-maintenance equipment-id))
)

(define-read-only (get-owner-equipment (owner principal))
    (default-to (list) (map-get? owner-equipment owner))
)

;; Public functions

;; Register certified technician
(define-public (register-technician
    (technician principal)
    (name (string-ascii 128))
    (certification-id (string-ascii 64))
    (specialization (string-ascii 128))
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set technicians technician {
            name: name,
            certification-id: certification-id,
            specialization: specialization,
            certified: true,
            services-completed: u0,
            rating: u100
        })
        (ok true)
    )
)

;; Register new equipment
(define-public (register-equipment
    (equipment-id-str (string-ascii 64))
    (model (string-ascii 128))
    (manufacturer (string-ascii 128))
    (operating-hours uint)
    (commissioning-notes (string-ascii 512))
)
    (let
        (
            (equipment-id (+ (var-get equipment-counter) u1))
        )
        (map-set equipment equipment-id {
            owner: tx-sender,
            equipment-id: equipment-id-str,
            model: model,
            manufacturer: manufacturer,
            installation-date: stacks-block-height,
            operating-hours: operating-hours,
            status: status-active,
            last-maintenance: stacks-block-height,
            commissioning-notes: commissioning-notes,
            active: true
        })
        
        (var-set equipment-counter equipment-id)
        (map-set owner-equipment tx-sender 
            (unwrap! (as-max-len? (append (get-owner-equipment tx-sender) equipment-id) u100) err-invalid-data))
        
        (ok equipment-id)
    )
)

;; Log maintenance
(define-public (log-maintenance
    (equipment-id uint)
    (maintenance-type uint)
    (description (string-ascii 512))
    (parts-replaced (string-ascii 256))
    (cost uint)
    (next-service-hours uint)
)
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
            (tech (unwrap! (map-get? technicians tx-sender) err-not-certified))
            (maintenance-id (+ (var-get maintenance-counter) u1))
        )
        (asserts! (get certified tech) err-not-certified)
        (asserts! (get active equip) err-equipment-inactive)
        (asserts! (and (>= maintenance-type maintenance-routine) 
                       (<= maintenance-type maintenance-repair)) err-invalid-data)
        
        ;; Create maintenance record
        (map-set maintenance-log maintenance-id {
            equipment-id: equipment-id,
            technician: tx-sender,
            maintenance-type: maintenance-type,
            description: description,
            parts-replaced: parts-replaced,
            hours-at-service: (get operating-hours equip),
            cost: cost,
            timestamp: stacks-block-height,
            next-service-hours: next-service-hours
        })
        
        ;; Update equipment
        (map-set equipment equipment-id (merge equip {
            last-maintenance: stacks-block-height,
            status: status-active
        }))
        
        ;; Update technician stats
        (map-set technicians tx-sender (merge tech {
            services-completed: (+ (get services-completed tech) u1)
        }))
        
        ;; Update maintenance history
        (var-set maintenance-counter maintenance-id)
        (map-set equipment-maintenance equipment-id 
            (unwrap! (as-max-len? (append (get-equipment-maintenance-history equipment-id) maintenance-id) u50) err-invalid-data))
        
        (ok maintenance-id)
    )
)

;; Update equipment operating hours
(define-public (update-operating-hours (equipment-id uint) (hours uint))
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get owner equip)) 
                      (is-some (map-get? technicians tx-sender))) err-unauthorized)
        
        (map-set equipment equipment-id (merge equip {operating-hours: hours}))
        (ok true)
    )
)

;; Create maintenance alert
(define-public (create-alert
    (equipment-id uint)
    (alert-type (string-ascii 64))
    (description (string-ascii 256))
    (priority uint)
)
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
            (alert-id (+ (var-get alert-counter) u1))
        )
        (asserts! (or (is-eq tx-sender (get owner equip)) 
                      (is-eq tx-sender contract-owner)) err-unauthorized)
        
        (map-set alerts alert-id {
            equipment-id: equipment-id,
            alert-type: alert-type,
            description: description,
            priority: priority,
            created-at: stacks-block-height,
            acknowledged: false,
            acknowledged-by: none,
            resolved: false
        })
        
        (var-set alert-counter alert-id)
        (ok alert-id)
    )
)

;; Acknowledge alert
(define-public (acknowledge-alert (alert-id uint))
    (let
        (
            (alert (unwrap! (map-get? alerts alert-id) err-not-found))
        )
        (map-set alerts alert-id (merge alert {
            acknowledged: true,
            acknowledged-by: (some tx-sender)
        }))
        (ok true)
    )
)

;; Resolve alert
(define-public (resolve-alert (alert-id uint))
    (let
        (
            (alert (unwrap! (map-get? alerts alert-id) err-not-found))
        )
        (asserts! (or (is-some (map-get? technicians tx-sender)) 
                      (is-eq tx-sender contract-owner)) err-unauthorized)
        
        (map-set alerts alert-id (merge alert {resolved: true}))
        (ok true)
    )
)

;; Add compliance certification
(define-public (add-compliance-cert
    (equipment-id uint)
    (cert-type (string-ascii 32))
    (expiry-date uint)
    (certificate-hash (string-ascii 128))
)
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender (get owner equip)) 
                      (is-eq tx-sender contract-owner)) err-unauthorized)
        
        (map-set compliance-records {equipment-id: equipment-id, cert-type: cert-type} {
            issuer: tx-sender,
            issue-date: stacks-block-height,
            expiry-date: expiry-date,
            certificate-hash: certificate-hash,
            valid: true
        })
        (ok true)
    )
)

;; Update equipment status
(define-public (update-equipment-status (equipment-id uint) (new-status uint))
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner equip)) err-unauthorized)
        (asserts! (and (>= new-status status-active) 
                       (<= new-status status-decommissioned)) err-invalid-data)
        
        (map-set equipment equipment-id (merge equip {status: new-status}))
        (ok true)
    )
)

;; Transfer equipment ownership
(define-public (transfer-equipment (equipment-id uint) (new-owner principal))
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner equip)) err-unauthorized)
        (asserts! (get active equip) err-equipment-inactive)
        
        (map-set equipment equipment-id (merge equip {owner: new-owner}))
        
        ;; Update owner lookups
        (map-set owner-equipment new-owner 
            (unwrap! (as-max-len? (append (get-owner-equipment new-owner) equipment-id) u100) err-invalid-data))
        
        (ok true)
    )
)

;; Deactivate equipment
(define-public (deactivate-equipment (equipment-id uint))
    (let
        (
            (equip (unwrap! (map-get? equipment equipment-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner equip)) err-unauthorized)
        
        (map-set equipment equipment-id (merge equip {
            active: false,
            status: status-decommissioned
        }))
        (ok true)
    )
)

;; Revoke technician certification
(define-public (revoke-technician (technician principal))
    (let
        (
            (tech (unwrap! (map-get? technicians technician) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set technicians technician (merge tech {certified: false}))
        (ok true)
    )
)

;; title: equipment-lifecycle-log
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

