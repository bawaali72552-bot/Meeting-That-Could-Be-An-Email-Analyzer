;; title: action-item-evaporation-rate
;; version: 1.0.0
;; summary: Tracks action items from meetings and measures completion rates
;; description: Monitors the lifecycle of meeting decisions and calculates evaporation rate

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-ACTION-ITEM-NOT-FOUND (err u201))
(define-constant ERR-INVALID-DESCRIPTION (err u202))
(define-constant ERR-INVALID-DUE-DATE (err u203))
(define-constant ERR-ALREADY-COMPLETED (err u204))
(define-constant ERR-MEETING-NOT-FOUND (err u205))
(define-constant ERR-INVALID-STATUS (err u206))
(define-constant ERR-ASSIGNEE-NOT-FOUND (err u207))

;; Constants for status values
(define-constant STATUS-PENDING u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-ABANDONED u4)

;; Constants for calculations
(define-constant BLOCKS-PER-DAY u144) ;; Approximate blocks per day on Stacks
(define-constant DEFAULT-DUE-DAYS u7)
(define-constant MAX-DUE-DAYS u90)
(define-constant EVAPORATION-THRESHOLD-DAYS u14)

;; Data variables
(define-data-var action-item-nonce uint u0)
(define-data-var total-action-items uint u0)
(define-data-var total-completed-items uint u0)
(define-data-var total-abandoned-items uint u0)
(define-data-var total-evaporated-items uint u0)

;; Action item data structure
(define-map action-items
  { action-id: uint }
  {
    description: (string-ascii 256),
    assignee: principal,
    creator: principal,
    meeting-id: uint,
    created-at: uint,
    due-date: uint,
    completed-at: (optional uint),
    status: uint,
    priority: uint,
    follow-up-count: uint
  }
)

;; Meeting action item tracking
(define-map meeting-action-items
  { meeting-id: uint }
  {
    total-items: uint,
    completed-items: uint,
    pending-items: uint,
    evaporation-rate: uint
  }
)

;; Assignee statistics
(define-map assignee-stats
  { assignee: principal }
  {
    total-assigned: uint,
    completed-count: uint,
    abandoned-count: uint,
    average-completion-time: uint,
    completion-rate: uint
  }
)

;; Action item history for assignees
(define-map assignee-action-history
  { assignee: principal, action-index: uint }
  { action-id: uint, status: uint }
)

;; Track assignee action count
(define-map assignee-action-count
  { assignee: principal }
  { count: uint }
)

;; Follow-up tracking
(define-map action-followups
  { action-id: uint, followup-index: uint }
  { timestamp: uint, note: (string-ascii 256), follower: principal }
)

;; Public function: Create a new action item
(define-public (create-action-item 
    (description (string-ascii 256)) 
    (assignee principal) 
    (meeting-id uint) 
    (due-in-days uint)
    (priority uint))
  (let
    (
      (action-id (+ (var-get action-item-nonce) u1))
      (current-time stacks-block-height)
      (due-date (+ current-time (* due-in-days BLOCKS-PER-DAY)))
    )
    ;; Validate inputs
    (asserts! (> (len description) u0) ERR-INVALID-DESCRIPTION)
    (asserts! (and (> due-in-days u0) (<= due-in-days MAX-DUE-DAYS)) ERR-INVALID-DUE-DATE)
    
    ;; Create action item
    (map-set action-items
      { action-id: action-id }
      {
        description: description,
        assignee: assignee,
        creator: tx-sender,
        meeting-id: meeting-id,
        created-at: current-time,
        due-date: due-date,
        completed-at: none,
        status: STATUS-PENDING,
        priority: priority,
        follow-up-count: u0
      }
    )
    
    ;; Update counters
    (var-set action-item-nonce action-id)
    (var-set total-action-items (+ (var-get total-action-items) u1))
    
    ;; Update meeting tracking
    (update-meeting-items meeting-id u1 u0)
    
    ;; Update assignee stats
    (initialize-assignee-stats assignee)
    (increment-assignee-actions assignee action-id STATUS-PENDING)
    
    (ok action-id)
  )
)

;; Public function: Update action item status
(define-public (update-action-status (action-id uint) (new-status uint))
  (let
    (
      (action-data (unwrap! (map-get? action-items { action-id: action-id }) ERR-ACTION-ITEM-NOT-FOUND))
      (current-time stacks-block-height)
    )
    ;; Only assignee or creator can update
    (asserts! (or (is-eq tx-sender (get assignee action-data)) (is-eq tx-sender (get creator action-data))) ERR-NOT-AUTHORIZED)
    ;; Validate status
    (asserts! (or (is-eq new-status STATUS-IN-PROGRESS) (is-eq new-status STATUS-COMPLETED) (is-eq new-status STATUS-ABANDONED)) ERR-INVALID-STATUS)
    
    ;; Handle completion
    (if (is-eq new-status STATUS-COMPLETED)
      (begin
        (map-set action-items
          { action-id: action-id }
          (merge action-data { 
            status: new-status, 
            completed-at: (some current-time) 
          })
        )
        (var-set total-completed-items (+ (var-get total-completed-items) u1))
        (update-meeting-items (get meeting-id action-data) u0 u1)
        (update-assignee-completion (get assignee action-data) current-time (get created-at action-data))
      )
      ;; Handle abandonment
      (if (is-eq new-status STATUS-ABANDONED)
        (begin
          (map-set action-items
            { action-id: action-id }
            (merge action-data { status: new-status })
          )
          (var-set total-abandoned-items (+ (var-get total-abandoned-items) u1))
          (update-assignee-abandonment (get assignee action-data))
        )
        ;; Handle in-progress
        (map-set action-items
          { action-id: action-id }
          (merge action-data { status: new-status })
        )
      )
    )
    
    (ok true)
  )
)

;; Public function: Add follow-up note to action item
(define-public (add-followup (action-id uint) (note (string-ascii 256)))
  (let
    (
      (action-data (unwrap! (map-get? action-items { action-id: action-id }) ERR-ACTION-ITEM-NOT-FOUND))
      (current-followup-count (get follow-up-count action-data))
      (new-followup-count (+ current-followup-count u1))
      (current-time stacks-block-height)
    )
    ;; Only assignee, creator, or authorized users can add follow-ups
    (asserts! (or (is-eq tx-sender (get assignee action-data)) (is-eq tx-sender (get creator action-data))) ERR-NOT-AUTHORIZED)
    
    ;; Add follow-up
    (map-set action-followups
      { action-id: action-id, followup-index: new-followup-count }
      { timestamp: current-time, note: note, follower: tx-sender }
    )
    
    ;; Update action item
    (map-set action-items
      { action-id: action-id }
      (merge action-data { follow-up-count: new-followup-count })
    )
    
    (ok new-followup-count)
  )
)

;; Public function: Mark overdue items as evaporated
(define-public (check-evaporation (action-id uint))
  (let
    (
      (action-data (unwrap! (map-get? action-items { action-id: action-id }) ERR-ACTION-ITEM-NOT-FOUND))
      (current-time stacks-block-height)
      (evaporation-threshold (+ (get due-date action-data) (* EVAPORATION-THRESHOLD-DAYS BLOCKS-PER-DAY)))
    )
    ;; Check if item is overdue and still pending
    (if (and 
          (is-eq (get status action-data) STATUS-PENDING)
          (>= current-time evaporation-threshold))
      (begin
        (map-set action-items
          { action-id: action-id }
          (merge action-data { status: STATUS-ABANDONED })
        )
        (var-set total-evaporated-items (+ (var-get total-evaporated-items) u1))
        (ok true)
      )
      (ok false)
    )
  )
)

;; Read-only: Get action item details
(define-read-only (get-action-item (action-id uint))
  (ok (unwrap! (map-get? action-items { action-id: action-id }) ERR-ACTION-ITEM-NOT-FOUND))
)

;; Read-only: Get meeting action item stats
(define-read-only (get-meeting-stats (meeting-id uint))
  (ok (unwrap! (map-get? meeting-action-items { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
)

;; Read-only: Get assignee statistics
(define-read-only (get-assignee-stats (assignee principal))
  (ok (unwrap! (map-get? assignee-stats { assignee: assignee }) ERR-ASSIGNEE-NOT-FOUND))
)

;; Read-only: Get follow-up details
(define-read-only (get-followup (action-id uint) (followup-index uint))
  (ok (map-get? action-followups { action-id: action-id, followup-index: followup-index }))
)

;; Read-only: Calculate completion rate for meeting
(define-read-only (calculate-meeting-completion-rate (meeting-id uint))
  (let
    (
      (meeting-stats (unwrap! (map-get? meeting-action-items { meeting-id: meeting-id }) ERR-MEETING-NOT-FOUND))
      (total (get total-items meeting-stats))
      (completed (get completed-items meeting-stats))
    )
    (if (is-eq total u0)
      (ok u0)
      (ok (/ (* completed u100) total))
    )
  )
)

;; Read-only: Get system-wide statistics
(define-read-only (get-system-stats)
  (let
    (
      (total (var-get total-action-items))
      (completed (var-get total-completed-items))
      (overall-rate (if (is-eq total u0) u0 (/ (* completed u100) total)))
    )
    (ok {
      total-items: total,
      completed-items: completed,
      abandoned-items: (var-get total-abandoned-items),
      evaporated-items: (var-get total-evaporated-items),
      completion-rate: overall-rate,
      current-nonce: (var-get action-item-nonce)
    })
  )
)

;; Read-only: Check if action item is overdue
(define-read-only (is-overdue (action-id uint))
  (let
    (
      (action-data (unwrap! (map-get? action-items { action-id: action-id }) ERR-ACTION-ITEM-NOT-FOUND))
      (current-time stacks-block-height)
    )
    (ok (>= current-time (get due-date action-data)))
  )
)

;; Read-only: Get assignee action history
(define-read-only (get-assignee-action-at-index (assignee principal) (index uint))
  (ok (map-get? assignee-action-history { assignee: assignee, action-index: index }))
)

;; Read-only: Get assignee action count
(define-read-only (get-assignee-action-count (assignee principal))
  (ok (default-to { count: u0 } (map-get? assignee-action-count { assignee: assignee })))
)

;; Private function: Update meeting action item tracking
(define-private (update-meeting-items (meeting-id uint) (new-items uint) (completed-items uint))
  (let
    (
      (current-stats (default-to
        { total-items: u0, completed-items: u0, pending-items: u0, evaporation-rate: u0 }
        (map-get? meeting-action-items { meeting-id: meeting-id })
      ))
      (new-total (+ (get total-items current-stats) new-items))
      (new-completed (+ (get completed-items current-stats) completed-items))
      (new-pending (- (+ (get pending-items current-stats) new-items) completed-items))
      (new-evap-rate (if (is-eq new-total u0) u0 (/ (* (- new-total new-completed) u100) new-total)))
    )
    (map-set meeting-action-items
      { meeting-id: meeting-id }
      {
        total-items: new-total,
        completed-items: new-completed,
        pending-items: new-pending,
        evaporation-rate: new-evap-rate
      }
    )
  )
)

;; Private function: Initialize assignee stats if not exists
(define-private (initialize-assignee-stats (assignee principal))
  (if (is-none (map-get? assignee-stats { assignee: assignee }))
    (map-set assignee-stats
      { assignee: assignee }
      {
        total-assigned: u1,
        completed-count: u0,
        abandoned-count: u0,
        average-completion-time: u0,
        completion-rate: u0
      }
    )
    (let
      (
        (current-stats (unwrap-panic (map-get? assignee-stats { assignee: assignee })))
      )
      (map-set assignee-stats
        { assignee: assignee }
        (merge current-stats { total-assigned: (+ (get total-assigned current-stats) u1) })
      )
    )
  )
)

;; Private function: Update assignee completion stats
(define-private (update-assignee-completion (assignee principal) (completion-time uint) (creation-time uint))
  (let
    (
      (current-stats (unwrap-panic (map-get? assignee-stats { assignee: assignee })))
      (time-taken (- completion-time creation-time))
      (new-completed (+ (get completed-count current-stats) u1))
      (new-avg (/ (+ (* (get average-completion-time current-stats) (get completed-count current-stats)) time-taken) new-completed))
      (new-rate (/ (* new-completed u100) (get total-assigned current-stats)))
    )
    (map-set assignee-stats
      { assignee: assignee }
      (merge current-stats {
        completed-count: new-completed,
        average-completion-time: new-avg,
        completion-rate: new-rate
      })
    )
  )
)

;; Private function: Update assignee abandonment stats
(define-private (update-assignee-abandonment (assignee principal))
  (let
    (
      (current-stats (unwrap-panic (map-get? assignee-stats { assignee: assignee })))
      (new-abandoned (+ (get abandoned-count current-stats) u1))
    )
    (map-set assignee-stats
      { assignee: assignee }
      (merge current-stats { abandoned-count: new-abandoned })
    )
  )
)

;; Private function: Add action to assignee history
(define-private (increment-assignee-actions (assignee principal) (action-id uint) (status uint))
  (let
    (
      (current-count-data (default-to { count: u0 } (map-get? assignee-action-count { assignee: assignee })))
      (current-count (get count current-count-data))
      (new-count (+ current-count u1))
    )
    (map-set assignee-action-history
      { assignee: assignee, action-index: new-count }
      { action-id: action-id, status: status }
    )
    (map-set assignee-action-count
      { assignee: assignee }
      { count: new-count }
    )
  )
)

