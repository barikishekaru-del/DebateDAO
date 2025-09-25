;; DebateDAO Debate Manager Contract
;; A comprehensive system for managing debates, arguments, and participant interactions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-DEBATE-NOT-FOUND (err u202))
(define-constant ERR-DEBATE-ENDED (err u203))
(define-constant ERR-DEBATE-NOT-ACTIVE (err u204))
(define-constant ERR-ALREADY-PARTICIPATED (err u205))
(define-constant ERR-INVALID-POSITION (err u206))
(define-constant ERR-ARGUMENT-NOT-FOUND (err u207))
(define-constant ERR-ALREADY-VOTED-ON-ARGUMENT (err u208))
(define-constant ERR-INVALID-PARAMETERS (err u209))
(define-constant ERR-INSUFFICIENT-REPUTATION (err u210))
(define-constant ERR-DEBATE-ACTIVE (err u211))

;; Debate statuses
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-CONCLUDED u2)
(define-constant STATUS-ARCHIVED u3)

;; Argument positions
(define-constant POSITION-FOR u1)
(define-constant POSITION-AGAINST u2)
(define-constant POSITION-NEUTRAL u3)

;; Configuration constants
(define-constant DEBATE-DURATION u288) ;; ~48 hours in blocks
(define-constant MIN-REPUTATION-TO-CREATE u50)
(define-constant MIN-REPUTATION-TO-MODERATE u200)
(define-constant REPUTATION-REWARD-ARGUMENT u10)
(define-constant REPUTATION-REWARD-VOTE u2)
(define-constant MAX-ARGUMENTS-PER-USER u5)

;; Data Variables
(define-data-var next-debate-id uint u1)
(define-data-var next-argument-id uint u1)
(define-data-var total-debates uint u0)
(define-data-var total-arguments uint u0)
(define-data-var platform-reputation-pool uint u10000)

;; Data Maps

;; Comprehensive debate structure
(define-map debates
  uint
  {
    creator: principal,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    category: (string-ascii 50),
    start-height: uint,
    end-height: uint,
    status: uint,
    participants-for: uint,
    participants-against: uint,
    participants-neutral: uint,
    total-arguments: uint,
    total-votes: uint,
    resolution: (optional (string-ascii 500)),
    moderator: (optional principal),
    featured: bool
  }
)

;; Individual arguments within debates
(define-map arguments
  uint
  {
    debate-id: uint,
    author: principal,
    position: uint, ;; 1=for, 2=against, 3=neutral
    content: (string-ascii 1000),
    timestamp: uint,
    votes-up: uint,
    votes-down: uint,
    reputation-earned: uint,
    is-flagged: bool,
    response-to: (optional uint) ;; ID of argument this responds to
  }
)

;; Track debate participation
(define-map debate-participants
  { debate-id: uint, participant: principal }
  {
    position: uint,
    arguments-made: uint,
    votes-cast: uint,
    reputation-change: int,
    join-height: uint
  }
)

;; Track votes on individual arguments
(define-map argument-votes
  { argument-id: uint, voter: principal }
  {
    vote: bool, ;; true=upvote, false=downvote
    cast-height: uint
  }
)

;; User reputation and statistics
(define-map user-stats
  principal
  {
    total-debates-created: uint,
    total-debates-participated: uint,
    total-arguments: uint,
    total-votes-cast: uint,
    reputation-earned: uint,
    reputation-lost: uint,
    quality-score: uint, ;; 0-1000
    is-moderator: bool,
    last-activity: uint
  }
)

;; Debate categories and metadata
(define-map debate-categories
  (string-ascii 50)
  {
    total-debates: uint,
    active-debates: uint,
    moderators: (list 10 principal)
  }
)

;; Read-only functions

;; Get debate information
(define-read-only (get-debate (debate-id uint))
  (map-get? debates debate-id)
)

;; Get argument details
(define-read-only (get-argument (argument-id uint))
  (map-get? arguments argument-id)
)

;; Get participant info for a debate
(define-read-only (get-participant-info (debate-id uint) (participant principal))
  (map-get? debate-participants { debate-id: debate-id, participant: participant })
)

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  (match (map-get? user-stats user)
    stats stats
    {
      total-debates-created: u0,
      total-debates-participated: u0,
      total-arguments: u0,
      total-votes-cast: u0,
      reputation-earned: u0,
      reputation-lost: u0,
      quality-score: u500,
      is-moderator: false,
      last-activity: u0
    }
  )
)

;; Check if user can create debate
(define-read-only (can-create-debate (user principal))
  (let
    (
      (stats (get-user-stats user))
      (net-reputation (- (get reputation-earned stats) (get reputation-lost stats)))
    )
    (>= net-reputation MIN-REPUTATION-TO-CREATE)
  )
)

;; Check if debate is active
(define-read-only (is-debate-active (debate-id uint))
  (match (map-get? debates debate-id)
    debate
    (and
      (is-eq (get status debate) STATUS-ACTIVE)
      (< stacks-block-height (get end-height debate))
    )
    false
  )
)

;; Get debate statistics
(define-read-only (get-debate-stats (debate-id uint))
  (match (map-get? debates debate-id)
    debate
    (some {
      participants-total: (+ (+ (get participants-for debate) (get participants-against debate)) (get participants-neutral debate)),
      arguments-total: (get total-arguments debate),
      votes-total: (get total-votes debate),
      time-remaining: (if (> (get end-height debate) stacks-block-height) (- (get end-height debate) stacks-block-height) u0),
      is-active: (is-debate-active debate-id)
    })
    none
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-debates: (var-get total-debates),
    total-arguments: (var-get total-arguments),
    active-debates: u0, ;; Would need to calculate
    reputation-pool: (var-get platform-reputation-pool),
    next-debate-id: (var-get next-debate-id)
  }
)

;; Public functions

;; Initialize user stats
(define-public (initialize-user)
  (let
    (
      (caller tx-sender)
    )
    (if (is-none (map-get? user-stats caller))
      (begin
        (map-set user-stats caller
          {
            total-debates-created: u0,
            total-debates-participated: u0,
            total-arguments: u0,
            total-votes-cast: u0,
            reputation-earned: u0,
            reputation-lost: u0,
            quality-score: u500,
            is-moderator: false,
            last-activity: stacks-block-height
          }
        )
        (ok true)
      )
      (ok false)
    )
  )
)

;; Create a new debate
(define-public (create-debate 
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (category (string-ascii 50))
)
  (let
    (
      (caller tx-sender)
      (debate-id (var-get next-debate-id))
      (current-height stacks-block-height)
      (end-height (+ current-height DEBATE-DURATION))
    )
    (if (can-create-debate caller)
      (begin
        ;; Initialize user stats if needed
        (unwrap-panic (initialize-user))
        
        ;; Create the debate
        (map-set debates debate-id
          {
            creator: caller,
            title: title,
            description: description,
            category: category,
            start-height: current-height,
            end-height: end-height,
            status: STATUS-ACTIVE,
            participants-for: u0,
            participants-against: u0,
            participants-neutral: u0,
            total-arguments: u0,
            total-votes: u0,
            resolution: none,
            moderator: none,
            featured: false
          }
        )
        
        ;; Update user stats
        (let
          (
            (current-stats (get-user-stats caller))
          )
          (map-set user-stats caller
            (merge current-stats
              {
                total-debates-created: (+ (get total-debates-created current-stats) u1),
                last-activity: current-height
              }
            )
          )
        )
        
        ;; Update global counters
        (var-set next-debate-id (+ debate-id u1))
        (var-set total-debates (+ (var-get total-debates) u1))
        
        (ok debate-id)
      )
      ERR-INSUFFICIENT-REPUTATION
    )
  )
)

;; Join a debate with a position
(define-public (join-debate (debate-id uint) (position uint))
  (let
    (
      (caller tx-sender)
      (participant-key { debate-id: debate-id, participant: caller })
    )
    (if (is-debate-active debate-id)
      (if (and (>= position u1) (<= position u3))
        (if (is-none (map-get? debate-participants participant-key))
          (match (map-get? debates debate-id)
            debate-data
            (begin
              ;; Initialize user if needed
              (unwrap-panic (initialize-user))
              
              ;; Add participant
              (map-set debate-participants participant-key
                {
                  position: position,
                  arguments-made: u0,
                  votes-cast: u0,
                  reputation-change: 0,
                  join-height: stacks-block-height
                }
              )
              
              ;; Update debate participant counts
              (let
                (
                  (updated-for (if (is-eq position POSITION-FOR) (+ (get participants-for debate-data) u1) (get participants-for debate-data)))
                  (updated-against (if (is-eq position POSITION-AGAINST) (+ (get participants-against debate-data) u1) (get participants-against debate-data)))
                  (updated-neutral (if (is-eq position POSITION-NEUTRAL) (+ (get participants-neutral debate-data) u1) (get participants-neutral debate-data)))
                )
                (map-set debates debate-id
                  (merge debate-data
                    {
                      participants-for: updated-for,
                      participants-against: updated-against,
                      participants-neutral: updated-neutral
                    }
                  )
                )
              )
              
              ;; Update user stats
              (let
                (
                  (current-stats (get-user-stats caller))
                )
                (map-set user-stats caller
                  (merge current-stats
                    {
                      total-debates-participated: (+ (get total-debates-participated current-stats) u1),
                      last-activity: stacks-block-height
                    }
                  )
                )
              )
              
              (ok true)
            )
            ERR-DEBATE-NOT-FOUND
          )
          ERR-ALREADY-PARTICIPATED
        )
        ERR-INVALID-POSITION
      )
      ERR-DEBATE-NOT-ACTIVE
    )
  )
)

;; Submit an argument to a debate
(define-public (submit-argument 
  (debate-id uint)
  (content (string-ascii 1000))
  (response-to (optional uint))
)
  (let
    (
      (caller tx-sender)
      (argument-id (var-get next-argument-id))
      (participant-key { debate-id: debate-id, participant: caller })
    )
    (if (is-debate-active debate-id)
      (match (map-get? debate-participants participant-key)
        participant-data
        (if (< (get arguments-made participant-data) MAX-ARGUMENTS-PER-USER)
          (begin
            ;; Create the argument
            (map-set arguments argument-id
              {
                debate-id: debate-id,
                author: caller,
                position: (get position participant-data),
                content: content,
                timestamp: stacks-block-height,
                votes-up: u0,
                votes-down: u0,
                reputation-earned: u0,
                is-flagged: false,
                response-to: response-to
              }
            )
            
            ;; Update participant data
            (map-set debate-participants participant-key
              (merge participant-data
                {
                  arguments-made: (+ (get arguments-made participant-data) u1),
                  reputation-change: (+ (get reputation-change participant-data) (to-int REPUTATION-REWARD-ARGUMENT))
                }
              )
            )
            
            ;; Update debate argument count
            (match (map-get? debates debate-id)
              debate-data
              (map-set debates debate-id
                (merge debate-data
                  {
                    total-arguments: (+ (get total-arguments debate-data) u1)
                  }
                )
              )
              true ;; Should not happen as we checked above
            )
            
            ;; Update user stats and reputation
            (let
              (
                (current-stats (get-user-stats caller))
              )
              (map-set user-stats caller
                (merge current-stats
                  {
                    total-arguments: (+ (get total-arguments current-stats) u1),
                    reputation-earned: (+ (get reputation-earned current-stats) REPUTATION-REWARD-ARGUMENT),
                    last-activity: stacks-block-height
                  }
                )
              )
            )
            
            ;; Update global counters
            (var-set next-argument-id (+ argument-id u1))
            (var-set total-arguments (+ (var-get total-arguments) u1))
            
            (ok argument-id)
          )
          ERR-INVALID-PARAMETERS ;; Max arguments reached
        )
        ERR-NOT-AUTHORIZED ;; Not a participant
      )
      ERR-DEBATE-NOT-ACTIVE
    )
  )
)

;; Vote on an argument
(define-public (vote-on-argument (argument-id uint) (upvote bool))
  (let
    (
      (caller tx-sender)
      (vote-key { argument-id: argument-id, voter: caller })
    )
    (if (is-none (map-get? argument-votes vote-key))
      (match (map-get? arguments argument-id)
        argument-data
        (let
          (
            (debate-id (get debate-id argument-data))
            (participant-key { debate-id: debate-id, participant: caller })
          )
          (if (is-some (map-get? debate-participants participant-key)) ;; Must be participant
            (if (is-debate-active debate-id)
              (begin
                ;; Record the vote
                (map-set argument-votes vote-key
                  {
                    vote: upvote,
                    cast-height: stacks-block-height
                  }
                )
                
                ;; Update argument vote counts
                (let
                  (
                    (updated-up (if upvote (+ (get votes-up argument-data) u1) (get votes-up argument-data)))
                    (updated-down (if upvote (get votes-down argument-data) (+ (get votes-down argument-data) u1)))
                  )
                  (map-set arguments argument-id
                    (merge argument-data
                      {
                        votes-up: updated-up,
                        votes-down: updated-down
                      }
                    )
                  )
                )
                
                ;; Update participant vote count
                (match (map-get? debate-participants participant-key)
                  participant-data
                  (map-set debate-participants participant-key
                    (merge participant-data
                      {
                        votes-cast: (+ (get votes-cast participant-data) u1),
                        reputation-change: (+ (get reputation-change participant-data) (to-int REPUTATION-REWARD-VOTE))
                      }
                    )
                  )
                  true
                )
                
                ;; Update debate total votes
                (match (map-get? debates debate-id)
                  debate-data
                  (map-set debates debate-id
                    (merge debate-data
                      {
                        total-votes: (+ (get total-votes debate-data) u1)
                      }
                    )
                  )
                  true
                )
                
                ;; Update user stats
                (let
                  (
                    (current-stats (get-user-stats caller))
                  )
                  (map-set user-stats caller
                    (merge current-stats
                      {
                        total-votes-cast: (+ (get total-votes-cast current-stats) u1),
                        reputation-earned: (+ (get reputation-earned current-stats) REPUTATION-REWARD-VOTE),
                        last-activity: stacks-block-height
                      }
                    )
                  )
                )
                
                (ok true)
              )
              ERR-DEBATE-NOT-ACTIVE
            )
            ERR-NOT-AUTHORIZED
          )
        )
        ERR-ARGUMENT-NOT-FOUND
      )
      ERR-ALREADY-VOTED-ON-ARGUMENT
    )
  )
)

;; Conclude a debate (can be called by creator or moderator)
(define-public (conclude-debate (debate-id uint) (resolution (string-ascii 500)))
  (let
    (
      (caller tx-sender)
    )
    (match (map-get? debates debate-id)
      debate-data
      (if (or 
        (is-eq caller (get creator debate-data))
        (is-eq caller CONTRACT-OWNER)
        (and (is-some (get moderator debate-data)) (is-eq caller (unwrap-panic (get moderator debate-data))))
      )
        (if (>= stacks-block-height (get end-height debate-data))
          (begin
            (map-set debates debate-id
              (merge debate-data
                {
                  status: STATUS-CONCLUDED,
                  resolution: (some resolution)
                }
              )
            )
            (ok true)
          )
          ERR-DEBATE-ACTIVE
        )
        ERR-NOT-AUTHORIZED
      )
      ERR-DEBATE-NOT-FOUND
    )
  )
)

;; Moderate content (flag inappropriate arguments)
(define-public (flag-argument (argument-id uint))
  (let
    (
      (caller tx-sender)
      (caller-stats (get-user-stats caller))
    )
    (if (or 
      (is-eq caller CONTRACT-OWNER)
      (and 
        (get is-moderator caller-stats)
        (>= (- (get reputation-earned caller-stats) (get reputation-lost caller-stats)) MIN-REPUTATION-TO-MODERATE)
      )
    )
      (match (map-get? arguments argument-id)
        argument-data
        (begin
          (map-set arguments argument-id
            (merge argument-data { is-flagged: true })
          )
          (ok true)
        )
        ERR-ARGUMENT-NOT-FOUND
      )
      ERR-NOT-AUTHORIZED
    )
  )
)

;; title: debate-manager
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

