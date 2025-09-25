;; DebateDAO Governance Contract
;; A comprehensive governance system for decentralized debate management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-MEMBER (err u101))
(define-constant ERR-ALREADY-VOTED (err u102))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u103))
(define-constant ERR-PROPOSAL-ENDED (err u104))
(define-constant ERR-PROPOSAL-ACTIVE (err u105))
(define-constant ERR-INSUFFICIENT-BALANCE (err u106))
(define-constant ERR-INVALID-VOTE (err u107))
(define-constant ERR-QUORUM-NOT-MET (err u108))
(define-constant ERR-MEMBER-EXISTS (err u109))
(define-constant ERR-INVALID-PARAMETERS (err u110))

;; Proposal statuses
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-PASSED u2)
(define-constant STATUS-REJECTED u3)
(define-constant STATUS-EXECUTED u4)

;; Voting options
(define-constant VOTE-YES true)
(define-constant VOTE-NO false)

;; Configuration constants
(define-constant PROPOSAL-DURATION u144) ;; ~24 hours in blocks
(define-constant MIN-QUORUM-PERCENTAGE u20) ;; 20% minimum participation
(define-constant VOTING-POWER-MULTIPLIER u100)

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var total-members uint u0)
(define-data-var treasury-balance uint u0)
(define-data-var governance-token-supply uint u1000000)

;; Data Maps

;; Member registry with reputation and voting power
(define-map members
  principal
  {
    reputation: uint,
    tokens: uint,
    join-height: uint,
    is-active: bool,
    proposals-created: uint,
    votes-cast: uint
  }
)

;; Comprehensive proposal structure
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: uint, ;; 1=governance, 2=spending, 3=parameter
    amount: uint, ;; for spending proposals
    recipient: (optional principal), ;; for spending proposals
    parameter-name: (string-ascii 50), ;; for parameter changes
    parameter-value: uint, ;; new parameter value
    votes-yes: uint,
    votes-no: uint,
    total-votes: uint,
    start-height: uint,
    end-height: uint,
    status: uint,
    quorum-met: bool,
    execution-height: (optional uint)
  }
)

;; Track individual votes to prevent double voting
(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    voting-power: uint,
    cast-height: uint
  }
)

;; Track proposal participation for reputation calculation
(define-map proposal-participants
  uint
  { unique-voters: uint }
)

;; Read-only functions

;; Get member information
(define-read-only (get-member (member principal))
  (map-get? members member)
)

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get voting record
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Calculate voting power based on tokens and reputation
(define-read-only (calculate-voting-power (member principal))
  (match (map-get? members member)
    member-data
    (let
      (
        (base-tokens (get tokens member-data))
        (reputation (get reputation member-data))
        (reputation-multiplier (+ u100 (/ (* reputation u50) u100)))
      )
      (/ (* base-tokens reputation-multiplier) u100)
    )
    u0
  )
)

;; Check if proposal is active
(define-read-only (is-proposal-active (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
    (and
      (is-eq (get status proposal) STATUS-ACTIVE)
      (< stacks-block-height (get end-height proposal))
    )
    false
  )
)

;; Calculate quorum threshold
(define-read-only (get-quorum-threshold)
  (/ (* (var-get total-members) MIN-QUORUM-PERCENTAGE) u100)
)

;; Get contract stats
(define-read-only (get-contract-stats)
  {
    total-members: (var-get total-members),
    treasury-balance: (var-get treasury-balance),
    next-proposal-id: (var-get next-proposal-id),
    token-supply: (var-get governance-token-supply)
  }
)

;; Public functions

;; Register as a member
(define-public (register-member)
  (let
    (
      (caller tx-sender)
      (current-height stacks-block-height)
    )
    (if (is-some (map-get? members caller))
      ERR-MEMBER-EXISTS
      (begin
        (map-set members caller
          {
            reputation: u100,
            tokens: u1000,
            join-height: current-height,
            is-active: true,
            proposals-created: u0,
            votes-cast: u0
          }
        )
        (var-set total-members (+ (var-get total-members) u1))
        (ok true)
      )
    )
  )
)

;; Create a new proposal
(define-public (create-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (proposal-type uint)
  (amount uint)
  (recipient (optional principal))
  (parameter-name (string-ascii 50))
  (parameter-value uint)
)
  (let
    (
      (caller tx-sender)
      (proposal-id (var-get next-proposal-id))
      (current-height stacks-block-height)
      (end-height (+ current-height PROPOSAL-DURATION))
    )
    (match (map-get? members caller)
      member-data
      (if (get is-active member-data)
        (begin
          (map-set proposals proposal-id
            {
              proposer: caller,
              title: title,
              description: description,
              proposal-type: proposal-type,
              amount: amount,
              recipient: recipient,
              parameter-name: parameter-name,
              parameter-value: parameter-value,
              votes-yes: u0,
              votes-no: u0,
              total-votes: u0,
              start-height: current-height,
              end-height: end-height,
              status: STATUS-ACTIVE,
              quorum-met: false,
              execution-height: none
            }
          )
          (map-set proposal-participants proposal-id { unique-voters: u0 })
          (map-set members caller
            (merge member-data { proposals-created: (+ (get proposals-created member-data) u1) })
          )
          (var-set next-proposal-id (+ proposal-id u1))
          (ok proposal-id)
        )
        ERR-NOT-MEMBER
      )
      ERR-NOT-MEMBER
    )
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (caller tx-sender)
      (vote-key { proposal-id: proposal-id, voter: caller })
    )
    (match (map-get? members caller)
      member-data
      (if (get is-active member-data)
        (match (map-get? proposals proposal-id)
          proposal-data
          (if (is-proposal-active proposal-id)
            (if (is-none (map-get? votes vote-key))
              (let
                (
                  (voting-power (calculate-voting-power caller))
                  (updated-yes (if vote 
                    (+ (get votes-yes proposal-data) voting-power)
                    (get votes-yes proposal-data)
                  ))
                  (updated-no (if vote
                    (get votes-no proposal-data)
                    (+ (get votes-no proposal-data) voting-power)
                  ))
                  (updated-total (+ (get total-votes proposal-data) voting-power))
                )
                (map-set votes vote-key
                  {
                    vote: vote,
                    voting-power: voting-power,
                    cast-height: stacks-block-height
                  }
                )
                (map-set proposals proposal-id
                  (merge proposal-data
                    {
                      votes-yes: updated-yes,
                      votes-no: updated-no,
                      total-votes: updated-total
                    }
                  )
                )
                (map-set members caller
                  (merge member-data { votes-cast: (+ (get votes-cast member-data) u1) })
                )
                (ok true)
              )
              ERR-ALREADY-VOTED
            )
            ERR-PROPOSAL-ENDED
          )
          ERR-PROPOSAL-NOT-FOUND
        )
        ERR-NOT-MEMBER
      )
      ERR-NOT-MEMBER
    )
  )
)

;; Finalize proposal (can be called by anyone after voting period ends)
(define-public (finalize-proposal (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal-data
    (if (and 
      (is-eq (get status proposal-data) STATUS-ACTIVE)
      (>= stacks-block-height (get end-height proposal-data))
    )
      (let
        (
          (total-participation (get total-votes proposal-data))
          (quorum-threshold (get-quorum-threshold))
          (quorum-met (>= total-participation quorum-threshold))
          (votes-yes (get votes-yes proposal-data))
          (votes-no (get votes-no proposal-data))
          (proposal-passed (and quorum-met (> votes-yes votes-no)))
          (new-status (if proposal-passed STATUS-PASSED STATUS-REJECTED))
        )
        (map-set proposals proposal-id
          (merge proposal-data
            {
              status: new-status,
              quorum-met: quorum-met
            }
          )
        )
        (ok new-status)
      )
      ERR-PROPOSAL-ACTIVE
    )
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; Execute passed proposal (owner only for now)
(define-public (execute-proposal (proposal-id uint))
  (if (is-eq tx-sender CONTRACT-OWNER)
    (match (map-get? proposals proposal-id)
      proposal-data
      (if (is-eq (get status proposal-data) STATUS-PASSED)
        (begin
          (map-set proposals proposal-id
            (merge proposal-data
              {
                status: STATUS-EXECUTED,
                execution-height: (some stacks-block-height)
              }
            )
          )
          ;; Here would be the actual execution logic based on proposal type
          (ok true)
        )
        ERR-INVALID-VOTE
      )
      ERR-PROPOSAL-NOT-FOUND
    )
    ERR-OWNER-ONLY
  )
)

;; Update member reputation (owner only)
(define-public (update-member-reputation (member principal) (new-reputation uint))
  (if (is-eq tx-sender CONTRACT-OWNER)
    (match (map-get? members member)
      member-data
      (begin
        (map-set members member
          (merge member-data { reputation: new-reputation })
        )
        (ok true)
      )
      ERR-NOT-MEMBER
    )
    ERR-OWNER-ONLY
  )
)

;; Emergency pause member (owner only)
(define-public (pause-member (member principal))
  (if (is-eq tx-sender CONTRACT-OWNER)
    (match (map-get? members member)
      member-data
      (begin
        (map-set members member
          (merge member-data { is-active: false })
        )
        (ok true)
      )
      ERR-NOT-MEMBER
    )
    ERR-OWNER-ONLY
  )
)

;; title: governance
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

