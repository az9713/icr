---
description: Show ICR session statistics
user_invocable: true
---

# ICR Statistics

Display quick statistics for the current session or all sessions.

## Usage

- `/icr:stats` - Current session stats
- `/icr:stats all` - All-time stats
- `/icr:stats today` - Today's stats across all sessions

## Output Format

### Current Session
```
ICR Statistics (Current Session)
---------------------------------------
Checks:     47      Avg confidence: 0.74
Approved:   45      Avg check time: 234ms
Blocked:     2      User response:  2.3s avg
Bypassed:    1      Trust mode:     OFF
---------------------------------------
```

### All-Time Stats
```
ICR Statistics (All Time)
---------------------------------------
Sessions:   15      Total receipts:  523
Period:     30 days Avg per session: 35

Approvals:  489 (94%)
Blocks:      28 (5%)
Bypasses:     6 (1%)

Severity breakdown:
  LOW:      312 (60%)
  MEDIUM:   156 (30%)
  HIGH:      45 (8%)
  CRITICAL:  10 (2%)

Avg confidence: 0.76
Trust mode usage: 23% of sessions
---------------------------------------
```

## Metrics Explained

| Metric | Description |
|--------|-------------|
| Checks | Total intent checks performed |
| Approved | Checks that proceeded (auto, AI, or human approved) |
| Blocked | Checks where action was rejected |
| Bypassed | Checks where user explicitly bypassed recommendation |
| Avg confidence | Mean confidence score across all checks |
| Avg check time | Mean time for ICR processing (not including user response) |
| User response | Mean time for user to respond to prompts |
| Trust mode | Whether trust mode is currently enabled |
