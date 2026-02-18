## Overview

This PR introduces a complete smart contract system for tracking meeting productivity impact on the Stacks blockchain. The system consists of two independent contracts that work together to quantify the hidden costs of meetings and measure action item follow-through.

## Changes

### New Smart Contracts

#### 1. Context-Switching Damage Calculator (`context-switching-damage-calculator.clar`)

A 322-line Clarity contract that tracks and calculates productivity losses from meeting interruptions.

**Key Features:**
- Records meeting details including duration, type, and participant count
- Automatically calculates flow state recovery time based on meeting length
- Tracks cumulative productivity loss per developer
- Maintains historical meeting records with timestamps
- Calculates productivity scores for individual developers
- Provides system-wide statistics and analytics

**Core Functions:**
- `record-meeting`: Creates a new meeting record with automatic productivity impact calculations
- `register-participation`: Allows developers to register their participation in meetings
- `update-recovery-time`: Enables organizers to adjust actual recovery time based on real experience
- `close-meeting`: Marks meetings as complete
- `get-developer-stats`: Retrieves comprehensive productivity metrics for any developer
- `get-meeting-info`: Returns detailed information about specific meetings
- `calculate-productivity-impact`: Simulates impact calculations without creating records

**Data Structures:**
- Meeting records with organizer, duration, type, and calculated metrics
- Developer statistics tracking interruption time and productivity scores
- Meeting participation tracking for detailed impact analysis
- Historical meeting indices for temporal analysis

#### 2. Action Item Evaporation Rate Tracker (`action-item-evaporation-rate.clar`)

A 420-line Clarity contract that monitors meeting action items and calculates completion rates.

**Key Features:**
- Creates and tracks action items from meetings
- Monitors status transitions (pending → in-progress → completed/abandoned)
- Automatically detects "evaporated" items that remain incomplete beyond threshold
- Tracks assignee performance with completion rates and average completion times
- Supports follow-up notes and progress updates
- Calculates meeting-level and system-wide completion statistics

**Core Functions:**
- `create-action-item`: Creates new action items with assignee, due date, and priority
- `update-action-status`: Updates item status with automatic statistics tracking
- `add-followup`: Adds progress notes to action items
- `check-evaporation`: Identifies overdue items that have "evaporated"
- `get-assignee-stats`: Retrieves performance metrics for team members
- `calculate-meeting-completion-rate`: Computes completion percentage for meeting outcomes
- `get-system-stats`: Returns platform-wide action item metrics

**Data Structures:**
- Action items with descriptions, assignees, deadlines, and status
- Meeting-level action item aggregations
- Assignee statistics including completion rates and averages
- Follow-up tracking for accountability
- Historical action item indices per assignee

### Technical Implementation

**Security & Validation:**
- Comprehensive error handling with descriptive error codes
- Input validation on all user-provided data
- Authorization checks ensuring only appropriate users can modify records
- No external contract dependencies for enhanced security

**Calculations:**
- Research-based flow recovery time constants (23-minute baseline)
- Context-switching overhead multipliers
- Dynamic productivity scoring algorithms
- Evaporation rate calculations based on configurable thresholds

**Architecture:**
- Zero cross-contract calls (fully independent contracts)
- No trait usage (simplified deployment)
- Clean separation of public, read-only, and private functions
- Optimized data structures for gas efficiency

### Testing & Validation

- Both contracts pass `clarinet check` with zero errors
- Syntactically valid Clarity code
- Type-safe function signatures
- Proper constant definitions and data map structures

### Line Count Statistics

- `context-switching-damage-calculator.clar`: 322 lines
- `action-item-evaporation-rate.clar`: 420 lines
- **Total**: 742 lines of production Clarity code

## Use Cases

**For Developers:**
- Track personal productivity impact from meetings
- Provide data-driven feedback on meeting necessity
- Monitor follow-through on action items assigned to them

**For Team Leads:**
- Identify meeting patterns that harm team productivity
- Measure action item completion rates across teams
- Make informed decisions about meeting frequency and format

**For Organizations:**
- Benchmark meeting efficiency across departments
- Create accountability for meeting outcomes
- Support culture shift toward asynchronous communication

## Configuration

Both contracts use on-chain constants for key parameters:

**Context-Switching Calculator:**
- `AVERAGE-FLOW-RECOVERY-MINUTES`: 23 minutes (research-backed)
- `MEETING-OVERHEAD-MULTIPLIER`: 3x (before/during/after)
- `MAX-MEETING-DURATION`: 480 minutes (8 hours)

**Action Item Tracker:**
- `BLOCKS-PER-DAY`: 144 (Stacks block production rate)
- `MAX-DUE-DAYS`: 90 days
- `EVAPORATION-THRESHOLD-DAYS`: 14 days past due date

## Deployment

Contracts are ready for deployment to:
- Stacks Devnet (local testing)
- Stacks Testnet (staging)
- Stacks Mainnet (production)

Configuration files included for all three environments in the `settings/` directory.

## Future Enhancements

- Integration with calendar systems via oracles
- Token rewards for high completion rates
- NFT badges for productivity milestones
- Cross-contract analytics dashboard
- Mobile-friendly dApp interface

## Testing Instructions

```bash
# Validate contracts
clarinet check

# Run test suite
npm install
npm test

# Interactive console testing
clarinet console
```

## Breaking Changes

None - this is a new feature addition with no existing dependencies.

## Co-Authored-By

Co-Authored-By: Warp <agent@warp.dev>
