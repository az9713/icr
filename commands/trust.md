---
description: Enable or disable ICR trust mode
user_invocable: true
---

# ICR Trust Mode

Trust mode reduces verification friction for known-safe workflows.

## Usage

- `/icr:trust on` - Enable trust mode
- `/icr:trust off` - Disable trust mode
- `/icr:trust status` - Show current trust mode status

## What Trust Mode Does

When enabled:
- LOW and MEDIUM severity actions auto-approve
- HIGH severity actions use AI review only
- CRITICAL severity actions still require human review (unless `trustModeForCritical` is enabled)

All actions are still logged to receipts with `trustModeEnabled: true`.

## Output Examples

### Enabling Trust Mode
```
Trust mode ENABLED

   - LOW/MEDIUM actions will auto-approve
   - HIGH actions use AI review only
   - CRITICAL actions still require human review

   All actions remain logged. Trust mode is for workflow efficiency,
   not for bypassing safety measures.

   Disable with: /icr:trust off
```

### Disabling Trust Mode
```
Trust mode DISABLED

Session summary:
  12 actions | 10 auto-approved | 1 AI reviewed | 1 human reviewed
```

### Status Check
```
Trust mode: OFF
Session stats: 5 checks | 4 approved | 1 blocked
```

## Warning

Trust mode is designed for workflow efficiency during known-safe operations, NOT for bypassing safety checks entirely. Use it when:
- You're doing routine development work
- You're confident about the task at hand
- You want fewer interruptions for low-risk actions

Do NOT use trust mode when:
- Working with sensitive data
- Running unfamiliar commands
- Operating in production environments
