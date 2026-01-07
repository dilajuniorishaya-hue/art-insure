;; ArtInsure - NFT Art Insurance DAO Smart Contract
;; A decentralized insurance system for NFT collectors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-insufficient-stake (err u103))
(define-constant err-policy-not-found (err u104))
(define-constant err-policy-expired (err u105))
(define-constant err-policy-already-claimed (err u106))
(define-constant err-invalid-premium (err u107))
(define-constant err-claim-not-found (err u108))
(define-constant err-already-voted (err u109))
(define-constant err-voting-ended (err u110))
(define-constant err-voting-active (err u111))
(define-constant err-insufficient-funds (err u112))
(define-constant err-invalid-amount (err u113))
(define-constant err-policy-active (err u114))
(define-constant err-not-policy-owner (err u115))
(define-constant err-claim-rejected (err u116))

;; Minimum stake to become a DAO member (100 STX)
(define-constant min-member-stake u100000000)

;; Voting parameters
(define-constant voting-period u144) ;; ~24 hours in blocks
(define-constant quorum-percentage u30) ;; 30% of members must vote
(define-constant approval-threshold u51) ;; 51% approval needed

;; Data Variables
(define-data-var next-policy-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var total-members uint u0)
(define-data-var total-staked uint u0)
(define-data-var premium-pool uint u0)
(define-data-var emergency-fund uint u0)

;; Data Maps

;; DAO Members
(define-map members
  principal
  {
    stake-amount: uint,
    voting-power: uint,
    joined-at: uint,
    active: bool
  }
)

;; Insurance Policies
(define-map policies
  uint
  {
    owner: principal,
    nft-contract: principal,
    nft-id: uint,
    coverage-amount: uint,
    premium-rate: uint,
    start-block: uint,
    end-block: uint,
    last-premium-payment: uint,
    total-premiums-paid: uint,
    status: (string-ascii 20)
  }
)

;; Claims
(define-map claims
  uint
  {
    policy-id: uint,
    claimant: principal,
    claim-amount: uint,
    evidence-hash: (string-ascii 256),
    submitted-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    total-voters: uint,
    status: (string-ascii 20)
  }
)

;; Claim Votes
(define-map claim-votes
  { claim-id: uint, voter: principal }
  { vote: bool, voting-power: uint }
)

;; Policy Owner Index
(define-map user-policies
  { owner: principal, policy-id: uint }
  bool
)

;; Premium Payment Tracking
(define-map premium-payments
  { policy-id: uint, payment-number: uint }
  { amount: uint, paid-at: uint }
)

;; Read-Only Functions

(define-read-only (get-member-info (member principal))
  (map-get? members member)
)

(define-read-only (get-policy (policy-id uint))
  (map-get? policies policy-id)
)

(define-read-only (get-claim (claim-id uint))
  (map-get? claims claim-id)
)

(define-read-only (get-claim-vote (claim-id uint) (voter principal))
  (map-get? claim-votes { claim-id: claim-id, voter: voter })
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (get-premium-pool)
  (ok (var-get premium-pool))
)

(define-read-only (get-emergency-fund)
  (ok (var-get emergency-fund))
)

(define-read-only (is-member (account principal))
  (match (map-get? members account)
    member (ok (get active member))
    (ok false)
  )
)

(define-read-only (calculate-premium (coverage-amount uint) (duration uint) (risk-factor uint))
  (let
    (
      (base-rate (/ (* coverage-amount risk-factor) u10000))
      (time-multiplier (/ duration u144))
    )
    (ok (* base-rate time-multiplier))
  )
)

(define-read-only (is-policy-active (policy-id uint))
  (match (map-get? policies policy-id)
    policy
      (ok (is-eq (get status policy) "active"))
    (ok false)
  )
)

(define-read-only (get-voting-power (member principal))
  (match (map-get? members member)
    member-data (ok (get voting-power member-data))
    (ok u0)
  )
)

;; Public Functions

;; DAO Membership Functions

(define-public (join-dao (stake-amount uint))
  (let
    (
      (member-exists (map-get? members tx-sender))
    )
    (asserts! (is-none member-exists) err-already-member)
    (asserts! (>= stake-amount min-member-stake) err-insufficient-stake)
    
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    (map-set members tx-sender {
      stake-amount: stake-amount,
      voting-power: (/ stake-amount u1000000),
      joined-at: stacks-block-height,
      active: true
    })
    
    (var-set total-members (+ (var-get total-members) u1))
    (var-set total-staked (+ (var-get total-staked) stake-amount))
    
    (ok true)
  )
)

(define-public (leave-dao)
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-member))
      (stake (get stake-amount member-data))
    )
    (asserts! (get active member-data) err-not-member)
    
    (try! (as-contract (stx-transfer? stake tx-sender tx-sender)))
    
    (map-set members tx-sender (merge member-data { active: false }))
    (var-set total-members (- (var-get total-members) u1))
    (var-set total-staked (- (var-get total-staked) stake))
    
    (ok stake)
  )
)

(define-public (increase-stake (additional-amount uint))
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-member))
      (current-stake (get stake-amount member-data))
      (new-stake (+ current-stake additional-amount))
    )
    (asserts! (get active member-data) err-not-member)
    (asserts! (> additional-amount u0) err-invalid-amount)
    
    (try! (stx-transfer? additional-amount tx-sender (as-contract tx-sender)))
    
    (map-set members tx-sender (merge member-data {
      stake-amount: new-stake,
      voting-power: (/ new-stake u1000000)
    }))
    
    (var-set total-staked (+ (var-get total-staked) additional-amount))
    
    (ok new-stake)
  )
)

;; Policy Management Functions

(define-public (create-policy 
    (nft-contract principal)
    (nft-id uint)
    (coverage-amount uint)
    (premium-rate uint)
    (duration uint)
  )
  (let
    (
      (policy-id (var-get next-policy-id))
      (member-data (unwrap! (map-get? members tx-sender) err-not-member))
      (end-block (+ stacks-block-height duration))
    )
    (asserts! (get active member-data) err-not-member)
    (asserts! (> coverage-amount u0) err-invalid-amount)
    (asserts! (> premium-rate u0) err-invalid-premium)
    (asserts! (> duration u0) err-invalid-amount)
    
    (map-set policies policy-id {
      owner: tx-sender,
      nft-contract: nft-contract,
      nft-id: nft-id,
      coverage-amount: coverage-amount,
      premium-rate: premium-rate,
      start-block: stacks-block-height,
      end-block: end-block,
      last-premium-payment: stacks-block-height,
      total-premiums-paid: u0,
      status: "active"
    })
    
    (map-set user-policies { owner: tx-sender, policy-id: policy-id } true)
    (var-set next-policy-id (+ policy-id u1))
    
    (ok policy-id)
  )
)

(define-public (pay-premium (policy-id uint) (amount uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
      (current-premiums (get total-premiums-paid policy))
    )
    (asserts! (is-eq (get owner policy) tx-sender) err-not-policy-owner)
    (asserts! (is-eq (get status policy) "active") err-policy-expired)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= amount (get premium-rate policy)) err-invalid-premium)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set policies policy-id (merge policy {
      last-premium-payment: stacks-block-height,
      total-premiums-paid: (+ current-premiums amount)
    }))
    
    (var-set premium-pool (+ (var-get premium-pool) amount))
    
    (ok true)
  )
)

(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
    )
    (asserts! (is-eq (get owner policy) tx-sender) err-not-policy-owner)
    (asserts! (is-eq (get status policy) "active") err-policy-active)
    
    (map-set policies policy-id (merge policy { status: "cancelled" }))
    
    (ok true)
  )
)

(define-public (renew-policy (policy-id uint) (additional-duration uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
      (new-end-block (+ (get end-block policy) additional-duration))
    )
    (asserts! (is-eq (get owner policy) tx-sender) err-not-policy-owner)
    (asserts! (or 
      (is-eq (get status policy) "active")
      (is-eq (get status policy) "expired")
    ) err-policy-already-claimed)
    (asserts! (> additional-duration u0) err-invalid-amount)
    
    (map-set policies policy-id (merge policy {
      end-block: new-end-block,
      status: "active"
    }))
    
    (ok new-end-block)
  )
)

;; Claims Management Functions

(define-public (submit-claim 
    (policy-id uint)
    (claim-amount uint)
    (evidence-hash (string-ascii 256))
  )
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
      (claim-id (var-get next-claim-id))
      (voting-ends (+ stacks-block-height voting-period))
    )
    (asserts! (is-eq (get owner policy) tx-sender) err-not-policy-owner)
    (asserts! (is-eq (get status policy) "active") err-policy-expired)
    (asserts! (<= claim-amount (get coverage-amount policy)) err-invalid-amount)
    (asserts! (> claim-amount u0) err-invalid-amount)
    
    (map-set claims claim-id {
      policy-id: policy-id,
      claimant: tx-sender,
      claim-amount: claim-amount,
      evidence-hash: evidence-hash,
      submitted-at: stacks-block-height,
      voting-ends-at: voting-ends,
      votes-for: u0,
      votes-against: u0,
      total-voters: u0,
      status: "pending"
    })
    
    (var-set next-claim-id (+ claim-id u1))
    
    (ok claim-id)
  )
)

(define-public (vote-on-claim (claim-id uint) (vote-for bool))
  (let
    (
      (claim (unwrap! (map-get? claims claim-id) err-claim-not-found))
      (member-data (unwrap! (map-get? members tx-sender) err-not-member))
      (voter-power (get voting-power member-data))
      (existing-vote (map-get? claim-votes { claim-id: claim-id, voter: tx-sender }))
    )
    (asserts! (get active member-data) err-not-member)
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (is-eq (get status claim) "pending") err-voting-ended)
    (asserts! (<= stacks-block-height (get voting-ends-at claim)) err-voting-ended)
    
    (map-set claim-votes 
      { claim-id: claim-id, voter: tx-sender }
      { vote: vote-for, voting-power: voter-power }
    )
    
    (map-set claims claim-id (merge claim {
      votes-for: (if vote-for (+ (get votes-for claim) voter-power) (get votes-for claim)),
      votes-against: (if vote-for (get votes-against claim) (+ (get votes-against claim) voter-power)),
      total-voters: (+ (get total-voters claim) u1)
    }))
    
    (ok true)
  )
)

(define-public (finalize-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims claim-id) err-claim-not-found))
      (policy (unwrap! (map-get? policies (get policy-id claim)) err-policy-not-found))
      (total-votes (+ (get votes-for claim) (get votes-against claim)))
      (approval-percentage (if (> total-votes u0)
        (/ (* (get votes-for claim) u100) total-votes)
        u0
      ))
      (quorum-met (>= (* (get total-voters claim) u100) 
        (* (var-get total-members) quorum-percentage)))
      (approved (and quorum-met (>= approval-percentage approval-threshold)))
    )
    (asserts! (is-eq (get status claim) "pending") err-voting-ended)
    (asserts! (> stacks-block-height (get voting-ends-at claim)) err-voting-active)
    
    (if approved
      (begin
        (asserts! (>= (var-get premium-pool) (get claim-amount claim)) err-insufficient-funds)
        
        (try! (as-contract (stx-transfer? (get claim-amount claim) tx-sender (get claimant claim))))
        
        (var-set premium-pool (- (var-get premium-pool) (get claim-amount claim)))
        
        (map-set claims claim-id (merge claim { status: "approved" }))
        (map-set policies (get policy-id claim) (merge policy { status: "claimed" }))
        
        (ok true)
      )
      (begin
        (map-set claims claim-id (merge claim { status: "rejected" }))
        (ok false)
      )
    )
  )
)

(define-public (reject-claim (claim-id uint))
  (let
    (
      (claim (unwrap! (map-get? claims claim-id) err-claim-not-found))
    )
    (asserts! (is-eq (get status claim) "pending") err-voting-ended)
    (asserts! (> stacks-block-height (get voting-ends-at claim)) err-voting-active)
    
    (map-set claims claim-id (merge claim { status: "rejected" }))
    
    (ok true)
  )
)

;; Treasury Management

(define-public (deposit-to-emergency-fund (amount uint))
  (let
    (
      (member-data (unwrap! (map-get? members tx-sender) err-not-member))
    )
    (asserts! (get active member-data) err-not-member)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (var-set emergency-fund (+ (var-get emergency-fund) amount))
    
    (ok true)
  )
)

(define-public (allocate-premium-to-emergency (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= (var-get premium-pool) amount) err-insufficient-funds)
    (asserts! (> amount u0) err-invalid-amount)
    
    (var-set premium-pool (- (var-get premium-pool) amount))
    (var-set emergency-fund (+ (var-get emergency-fund) amount))
    
    (ok true)
  )
)

;; Administrative Functions

(define-public (update-policy-status (policy-id uint) (new-status (string-ascii 20)))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set policies policy-id (merge policy { status: new-status }))
    
    (ok true)
  )
)

;; title: art-insure-dao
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

