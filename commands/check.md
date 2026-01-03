---
description: Manually trigger intent check on next action
user_invocable: true
---

# ICR Manual Check

Force an intent check on the very next tool call, regardless of severity or confidence.

## Usage

- `/icr:check` - Enable manual check for next action

## Behavior

1. Sets session flag: `manualCheckNext = true`
2. The next tool call triggers HUMAN_REVIEW regardless of thresholds
3. The flag is automatically cleared after the check

## Use Cases

This is useful when you want to:
- See the intent interpretation for an action that would normally auto-approve
- Verify what Claude understands before a routine operation
- Debug intent generation for a specific tool call
- Get a second look at something you're unsure about

## Example

```
> /icr:check
Manual check enabled for next action.
The next tool call will require human review regardless of severity.

> Create a config file at /app/config.json

ICR INTENT CHECK (Manual)
--------------------------
Task: Create new file at /app/config.json with default configuration
Severity: LOW | Confidence: 0.85 | Route: HUMAN_REVIEW (manual override)

[1] Proceed  [2] Edit  [3] Abort  [4] Explain
```

## Notes

- The manual check flag only applies to the next tool call
- After the check (whether you proceed, edit, or abort), the flag is cleared
- Subsequent actions return to normal threshold-based routing
