---
description: View ICR receipt history and audit trail
user_invocable: true
---

# ICR Receipts

View the intent check receipt history for this session or all sessions.

## Usage

- `/icr:receipts` - Show recent receipts in current session
- `/icr:receipts session` - All receipts in current session
- `/icr:receipts all` - All receipts across all sessions
- `/icr:receipts <id>` - Show specific receipt details

## Display Format

When showing receipts, display them in a table format:

```
ICR Receipt History (Session abc123)
---------------------------------------------------------------------
 #   | Time     | Tool       | Severity | Confidence | Decision      | Outcome
---------------------------------------------------------------------
 001 | 10:00:00 | Write      | MEDIUM   | 0.78       | AUTO_APPROVE  | Proceeded
 002 | 10:00:15 | Bash       | CRITICAL | 0.62       | HUMAN_REVIEW  | Approved
 003 | 10:00:30 | Edit       | MEDIUM   | 0.71       | AI_REVIEW     | AI Approved
 004 | 10:01:00 | Bash       | HIGH     | 0.45       | HUMAN_REVIEW  | Blocked
---------------------------------------------------------------------
Total: 4 | Auto: 1 | AI: 1 | Human: 2 | Blocked: 1 | Bypassed: 0
```

## Detailed View

For specific receipt details (`/icr:receipts <id>`), show the full receipt including:
- Timing information (when check started, duration)
- Intent document (task, affected resources, boundaries)
- Classification (severity, confidence breakdown)
- Decision path (route, thresholds used)
- Execution outcome (proceeded, checkpoint info)

## Implementation

Read receipts from: `.claude/icr/receipts/<date>/session-<id>/`

The receipt files are JSON format with all intent check data.
