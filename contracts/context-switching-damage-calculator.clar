;; title: context-switching-damage-calculator
;; version: 1.0.0
;; summary: Calculates productivity loss from meeting-induced context switching
;; description: Tracks meeting interruptions and calculates the real cost in developer flow time

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-MEETING-NOT-FOUND (err u101))
(define-constant ERR-INVALID-DURATION (err u102))
(define-constant ERR-INVALID-RECOVERY-TIME (err u103))
(define-constant ERR-DEVELOPER-NOT-FOUND (err u104))
(define-constant ERR-ALREADY-EXISTS (err u105))
(define-constant ERR-INVALID-PARTICIPANTS (err u106))

;; Constants for calculations
(define-constant AVERAGE-FLOW-RECOVERY-MINUTES u23) ;; Research shows ~23 minutes to regain focus
(define-constant MEETING-OVERHEAD-MULTIPLIER u3) ;; Context switch happens before, during, after
(define-constant MAX-MEETING-DURATION u480) ;; 8 hours in minutes
(define-constant PRODUCTIVITY-SCORE-BASE u100)

;; Data variables
(define-data-var meeting-nonce uint u0)
(define-data-var total-meetings-recorded uint u0)
(define-data-var total-productivity-loss-minutes uint u0)

;; Meeting data structure
(define-map meetings
  { meeting-id: uint }
  {
    organizer: principal,
    duration-minutes: uint,
    meeting-type: (string-ascii 50),
    participant-count: uint,
    scheduled-time: uint,
    flow-recovery-time: uint,
    total-productivity-loss: uint,
    is-active: bool
  }
)

;; Developer productivity tracking
(define-map developer-stats
  { developer: principal }
  {
    total-meetings: uint,
    total-interruption-time: uint,
    total-recovery-time: uint,
    cumulative-productivity-loss: uint,
    last-meeting-time: uint,
    productivity-score: uint
  }
)

;; Meeting participation tracking
(define-map meeting-participants
  { meeting-id: uint, participant: principal }
  { attended: bool, impact-score: uint }
)

;; Developer meeting history
(define-map developer-meeting-history
  { developer: principal, meeting-index: uint }
  { meeting-id: uint, timestamp: uint }
)

;; Track developer meeting count for indexing
(define-map developer-meeting-count
  { developer: principal }
  { count: uint }
)

;; Public function: Record a new meeting
(define-public (record-meeting (duration-minutes uint) (meeting-type (string-ascii 50)) (participant-count uint))
  (let
    (
      (meeting-id (+ (var-get meeting-nonce) u1))
      (current-time stacks-block-height)
      (calculated-recovery-time (calculate-recovery-time duration-minutes))
      (total-loss (calculate-total-productivity-loss duration-minutes calculated-recovery-time participant-count))
    )
    ;; Validate inputs
    (asserts! (and (> duration-minutes u0) (<= duration-minutes MAX-MEETING-DURATION)) ERR-INVALID-DURATION)
    (asserts! (> participant-count u0) ERR-INVALID-PARTICIPANTS)
    
    ;; Store meeting data
    (map-set meetings
      { meeting-id: meeting-id }
      {
        organizer: tx-sender,
        duration-minutes: duration-minutes,
        meeting-type: meeting-type,
        participant-count: participant-count,
        scheduled-time: current-time,
        flow-recovery-time: calculated-recovery-time,
        total-productivity-loss: total-loss,
        is-active: true
      }
    )
    
    ;; Update global counters
    (var-set meeting-nonce meeting-id)
    (var-set total-meetings-recorded (+ (var-get total-meetings-recorded) u1))
    (var-set total-productivity-loss-minutes (+ (var-get total-productivity-loss-minutes) total-loss))
    
    ;; Update organizer stats
    (update-developer-stats tx-sender duration-minutes calculated-recovery-time total-loss current-time)
    
    (ok meeting-id)
  )
)

;; Public function: Register participation in a meeting
(define-public (register-participation (meeting-id uint))
  (let
    (
      (meeting-data (unwrap! (map-get? meetings { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
      (duration (get duration-minutes meeting-data))
      (recovery-time (get flow-recovery-time meeting-data))
      (participant-impact (/ (get total-productivity-loss meeting-data) (get participant-count meeting-data)))
      (current-time stacks-block-height)
    )
    ;; Ensure meeting is active
    (asserts! (get is-active meeting-data) ERR-MEETING-NOT-FOUND)
    
    ;; Record participation
    (map-set meeting-participants
      { meeting-id: meeting-id, participant: tx-sender }
      { attended: true, impact-score: participant-impact }
    )
    
    ;; Update developer stats
    (update-developer-stats tx-sender duration recovery-time participant-impact current-time)
    
    ;; Add to developer meeting history
    (add-to-meeting-history tx-sender meeting-id current-time)
    
    (ok true)
  )
)

;; Public function: Update flow recovery time for a meeting
(define-public (update-recovery-time (meeting-id uint) (actual-recovery-minutes uint))
  (let
    (
      (meeting-data (unwrap! (map-get? meetings { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
    )
    ;; Only organizer can update
    (asserts! (is-eq tx-sender (get organizer meeting-data)) ERR-NOT-AUTHORIZED)
    (asserts! (<= actual-recovery-minutes u240) ERR-INVALID-RECOVERY-TIME)
    
    ;; Update meeting with actual recovery time
    (map-set meetings
      { meeting-id: meeting-id }
      (merge meeting-data { flow-recovery-time: actual-recovery-minutes })
    )
    
    (ok true)
  )
)

;; Public function: Close a meeting (mark as complete)
(define-public (close-meeting (meeting-id uint))
  (let
    (
      (meeting-data (unwrap! (map-get? meetings { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get organizer meeting-data)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active meeting-data) ERR-MEETING-NOT-FOUND)
    
    (map-set meetings
      { meeting-id: meeting-id }
      (merge meeting-data { is-active: false })
    )
    
    (ok true)
  )
)

;; Read-only: Get meeting details
(define-read-only (get-meeting-info (meeting-id uint))
  (ok (unwrap! (map-get? meetings { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
)

;; Read-only: Get developer productivity stats
(define-read-only (get-developer-stats (developer principal))
  (ok (unwrap! (map-get? developer-stats { developer: developer }) ERR-DEVELOPER-NOT-FOUND))
)

;; Read-only: Get developer impact for specific meeting
(define-read-only (get-developer-meeting-impact (meeting-id uint) (developer principal))
  (ok (map-get? meeting-participants { meeting-id: meeting-id, participant: developer }))
)

;; Read-only: Calculate productivity loss for given parameters
(define-read-only (calculate-productivity-impact (duration-minutes uint) (participant-count uint))
  (let
    (
      (recovery-time (calculate-recovery-time duration-minutes))
      (total-loss (calculate-total-productivity-loss duration-minutes recovery-time participant-count))
    )
    (ok {
      meeting-duration: duration-minutes,
      recovery-time: recovery-time,
      per-person-loss: total-loss,
      team-total-loss: (* total-loss participant-count)
    })
  )
)

;; Read-only: Get total system statistics
(define-read-only (get-system-stats)
  (ok {
    total-meetings: (var-get total-meetings-recorded),
    total-productivity-loss: (var-get total-productivity-loss-minutes),
    current-meeting-nonce: (var-get meeting-nonce)
  })
)

;; Read-only: Get developer meeting history
(define-read-only (get-developer-meeting-at-index (developer principal) (index uint))
  (ok (map-get? developer-meeting-history { developer: developer, meeting-index: index }))
)

;; Read-only: Get developer total meeting count
(define-read-only (get-developer-meeting-count (developer principal))
  (ok (default-to { count: u0 } (map-get? developer-meeting-count { developer: developer })))
)

;; Private function: Calculate flow state recovery time
(define-private (calculate-recovery-time (duration-minutes uint))
  (if (<= duration-minutes u15)
    AVERAGE-FLOW-RECOVERY-MINUTES
    (if (<= duration-minutes u30)
      (* AVERAGE-FLOW-RECOVERY-MINUTES u2)
      (if (<= duration-minutes u60)
        (* AVERAGE-FLOW-RECOVERY-MINUTES u3)
        (* AVERAGE-FLOW-RECOVERY-MINUTES u4)
      )
    )
  )
)

;; Private function: Calculate total productivity loss
(define-private (calculate-total-productivity-loss (duration uint) (recovery uint) (participants uint))
  (let
    (
      (base-loss (+ duration recovery))
      (context-switch-overhead (/ (* base-loss MEETING-OVERHEAD-MULTIPLIER) u10))
    )
    (+ base-loss context-switch-overhead)
  )
)

;; Private function: Update developer statistics
(define-private (update-developer-stats (developer principal) (duration uint) (recovery uint) (loss uint) (timestamp uint))
  (let
    (
      (current-stats (default-to 
        {
          total-meetings: u0,
          total-interruption-time: u0,
          total-recovery-time: u0,
          cumulative-productivity-loss: u0,
          last-meeting-time: u0,
          productivity-score: PRODUCTIVITY-SCORE-BASE
        }
        (map-get? developer-stats { developer: developer })
      ))
      (new-total-meetings (+ (get total-meetings current-stats) u1))
      (new-productivity-score (calculate-productivity-score new-total-meetings (+ (get cumulative-productivity-loss current-stats) loss)))
    )
    (map-set developer-stats
      { developer: developer }
      {
        total-meetings: new-total-meetings,
        total-interruption-time: (+ (get total-interruption-time current-stats) duration),
        total-recovery-time: (+ (get total-recovery-time current-stats) recovery),
        cumulative-productivity-loss: (+ (get cumulative-productivity-loss current-stats) loss),
        last-meeting-time: timestamp,
        productivity-score: new-productivity-score
      }
    )
  )
)

;; Private function: Calculate productivity score (higher is better)
(define-private (calculate-productivity-score (meeting-count uint) (total-loss uint))
  (if (is-eq total-loss u0)
    PRODUCTIVITY-SCORE-BASE
    (let
      (
        (average-loss-per-meeting (/ total-loss meeting-count))
        (penalty (/ average-loss-per-meeting u10))
      )
      (if (> penalty PRODUCTIVITY-SCORE-BASE)
        u0
        (- PRODUCTIVITY-SCORE-BASE penalty)
      )
    )
  )
)

;; Private function: Add meeting to developer history
(define-private (add-to-meeting-history (developer principal) (meeting-id uint) (timestamp uint))
  (let
    (
      (current-count-data (default-to { count: u0 } (map-get? developer-meeting-count { developer: developer })))
      (current-count (get count current-count-data))
      (new-count (+ current-count u1))
    )
    (map-set developer-meeting-history
      { developer: developer, meeting-index: new-count }
      { meeting-id: meeting-id, timestamp: timestamp }
    )
    (map-set developer-meeting-count
      { developer: developer }
      { count: new-count }
    )
  )
)

