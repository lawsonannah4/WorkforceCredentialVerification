;; Title: credential-issuer
;; Summary: Professional credential verification system for issuing and validating blockchain-based certifications
;; Version: 1.0.0

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CREDENTIAL-NOT-FOUND (err u101))
(define-constant ERR-CREDENTIAL-EXPIRED (err u102))
(define-constant ERR-INVALID-CREDENTIAL-TYPE (err u103))
(define-constant ERR-ALREADY-ISSUED (err u104))
(define-constant ERR-INVALID-EXPIRY-DATE (err u105))
(define-constant ERR-ISSUER-NOT-FOUND (err u106))
(define-constant ERR-UNAUTHORIZED-ISSUER (err u107))
(define-constant ERR-REVOKED-CREDENTIAL (err u108))

;; Contract owner for administrative functions
(define-constant CONTRACT-OWNER tx-sender)

;; Data structures for credential types
(define-constant CERTIFICATION-SOFTWARE u1)
(define-constant CERTIFICATION-MEDICAL u2)
(define-constant CERTIFICATION-CONSTRUCTION u3)
(define-constant CERTIFICATION-FINANCIAL u4)
(define-constant CERTIFICATION-EDUCATION u5)
(define-constant LICENSE-PROFESSIONAL u6)
(define-constant LICENSE-TRADE u7)
(define-constant EXPERIENCE-VERIFIED u8)

;; Data maps for storing credential information
(define-map credentials
  { credential-id: uint }
  {
    holder: principal,
    issuer: principal,
    credential-type: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    issue-date: uint,
    expiry-date: uint,
    is-active: bool,
    verification-count: uint
  }
)

;; Map to track authorized credential issuers
(define-map authorized-issuers
  { issuer: principal }
  {
    organization-name: (string-ascii 100),
    registration-date: uint,
    is-active: bool,
    issued-count: uint,
    authorization-level: uint
  }
)

;; Map to track user credentials for easy lookup
(define-map user-credentials
  { holder: principal, credential-type: uint }
  { credential-ids: (list 50 uint) }
)

;; Map to track revoked credentials
(define-map revoked-credentials
  { credential-id: uint }
  {
    revocation-date: uint,
    revoked-by: principal,
    reason: (string-ascii 200)
  }
)

;; Counter for unique credential IDs
(define-data-var credential-counter uint u0)

;; Administrative functions
(define-public (authorize-issuer (issuer principal) (org-name (string-ascii 100)) (auth-level uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-issuers
      { issuer: issuer }
      {
        organization-name: org-name,
        registration-date: stacks-block-height,
        is-active: true,
        issued-count: u0,
        authorization-level: auth-level
      }
    ))
  )
)

(define-public (revoke-issuer-authorization (issuer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? authorized-issuers { issuer: issuer })
      issuer-data
      (ok (map-set authorized-issuers
        { issuer: issuer }
        (merge issuer-data { is-active: false })
      ))
      ERR-ISSUER-NOT-FOUND
    )
  )
)

;; Core credential issuance function
(define-public (issue-credential
  (recipient principal)
  (credential-type uint)
  (title (string-ascii 100))
  (description (string-ascii 500))
  (expiry-date uint)
)
  (let
    (
      (credential-id (+ (var-get credential-counter) u1))
      (current-block stacks-block-height)
    )
    (begin
      ;; Verify issuer authorization
      (asserts! (is-authorized-issuer tx-sender) ERR-UNAUTHORIZED-ISSUER)
      ;; Validate credential type
      (asserts! (is-valid-credential-type credential-type) ERR-INVALID-CREDENTIAL-TYPE)
      ;; Validate expiry date
      (asserts! (> expiry-date current-block) ERR-INVALID-EXPIRY-DATE)
      ;; Check if credential already exists for this user and type
      (asserts! (is-none (get-active-credential recipient credential-type)) ERR-ALREADY-ISSUED)
      
      ;; Create the credential
      (map-set credentials
        { credential-id: credential-id }
        {
          holder: recipient,
          issuer: tx-sender,
          credential-type: credential-type,
          title: title,
          description: description,
          issue-date: current-block,
          expiry-date: expiry-date,
          is-active: true,
          verification-count: u0
        }
      )
      
      ;; Update user credentials list
      (update-user-credentials recipient credential-type credential-id)
      
      ;; Update issuer statistics
      (update-issuer-stats tx-sender)
      
      ;; Increment credential counter
      (var-set credential-counter credential-id)
      
      (ok credential-id)
    )
  )
)

;; Verification function for employers
(define-public (verify-credential (credential-id uint))
  (match (map-get? credentials { credential-id: credential-id })
    credential-data
    (begin
      ;; Check if credential is revoked
      (asserts! (is-none (map-get? revoked-credentials { credential-id: credential-id })) ERR-REVOKED-CREDENTIAL)
      ;; Check if credential is expired
      (asserts! (> (get expiry-date credential-data) stacks-block-height) ERR-CREDENTIAL-EXPIRED)
      ;; Increment verification counter
      (map-set credentials
        { credential-id: credential-id }
        (merge credential-data { verification-count: (+ (get verification-count credential-data) u1) })
      )
      (ok credential-data)
    )
    ERR-CREDENTIAL-NOT-FOUND
  )
)

;; Function to revoke a credential
(define-public (revoke-credential (credential-id uint) (reason (string-ascii 200)))
  (match (map-get? credentials { credential-id: credential-id })
    credential-data
    (begin
      ;; Only issuer or contract owner can revoke
      (asserts! (or (is-eq tx-sender (get issuer credential-data)) (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
      ;; Mark credential as revoked
      (map-set revoked-credentials
        { credential-id: credential-id }
        {
          revocation-date: stacks-block-height,
          revoked-by: tx-sender,
          reason: reason
        }
      )
      ;; Deactivate the credential
      (ok (map-set credentials
        { credential-id: credential-id }
        (merge credential-data { is-active: false })
      ))
    )
    ERR-CREDENTIAL-NOT-FOUND
  )
)

;; Helper functions
(define-private (is-authorized-issuer (issuer principal))
  (match (map-get? authorized-issuers { issuer: issuer })
    issuer-data (get is-active issuer-data)
    false
  )
)

(define-private (is-valid-credential-type (cred-type uint))
  (or
    (is-eq cred-type CERTIFICATION-SOFTWARE)
    (is-eq cred-type CERTIFICATION-MEDICAL)
    (is-eq cred-type CERTIFICATION-CONSTRUCTION)
    (is-eq cred-type CERTIFICATION-FINANCIAL)
    (is-eq cred-type CERTIFICATION-EDUCATION)
    (is-eq cred-type LICENSE-PROFESSIONAL)
    (is-eq cred-type LICENSE-TRADE)
    (is-eq cred-type EXPERIENCE-VERIFIED)
  )
)

(define-private (get-active-credential (holder principal) (cred-type uint))
  (match (map-get? user-credentials { holder: holder, credential-type: cred-type })
    user-creds
    (let ((cred-ids (get credential-ids user-creds)))
      (find-active-credential-in-list cred-ids)
    )
    none
  )
)

(define-private (find-active-credential-in-list (cred-ids (list 50 uint)))
  (fold check-credential-active cred-ids none)
)

(define-private (check-credential-active (cred-id uint) (current-result (optional uint)))
  (if (is-some current-result)
    current-result
    (match (map-get? credentials { credential-id: cred-id })
      cred-data
      (if (and (get is-active cred-data) (> (get expiry-date cred-data) stacks-block-height))
        (some cred-id)
        none
      )
      none
    )
  )
)

(define-private (update-user-credentials (holder principal) (cred-type uint) (cred-id uint))
  (match (map-get? user-credentials { holder: holder, credential-type: cred-type })
    existing-creds
    (let ((current-ids (get credential-ids existing-creds)))
      (map-set user-credentials
        { holder: holder, credential-type: cred-type }
        { credential-ids: (unwrap-panic (as-max-len? (append current-ids cred-id) u50)) }
      )
    )
    (map-set user-credentials
      { holder: holder, credential-type: cred-type }
      { credential-ids: (list cred-id) }
    )
  )
)

(define-private (update-issuer-stats (issuer principal))
  (match (map-get? authorized-issuers { issuer: issuer })
    issuer-data
    (map-set authorized-issuers
      { issuer: issuer }
      (merge issuer-data { issued-count: (+ (get issued-count issuer-data) u1) })
    )
    false
  )
)

;; Read-only functions for querying data
(define-read-only (get-credential (credential-id uint))
  (map-get? credentials { credential-id: credential-id })
)

(define-read-only (get-issuer-info (issuer principal))
  (map-get? authorized-issuers { issuer: issuer })
)

(define-read-only (get-user-credentials (holder principal) (cred-type uint))
  (map-get? user-credentials { holder: holder, credential-type: cred-type })
)

(define-read-only (is-credential-valid (credential-id uint))
  (match (map-get? credentials { credential-id: credential-id })
    cred-data
    (and
      (get is-active cred-data)
      (> (get expiry-date cred-data) stacks-block-height)
      (is-none (map-get? revoked-credentials { credential-id: credential-id }))
    )
    false
  )
)

(define-read-only (get-revocation-info (credential-id uint))
  (map-get? revoked-credentials { credential-id: credential-id })
)

(define-read-only (get-credential-count)
  (var-get credential-counter)
)
