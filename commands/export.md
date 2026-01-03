---
description: Export ICR receipts to file
user_invocable: true
---

# ICR Export

Export receipts to a file for external analysis, compliance, or backup.

## Usage

- `/icr:export json` - Export as JSON
- `/icr:export csv` - Export as CSV
- `/icr:export json --filter severity=CRITICAL` - Filter by severity
- `/icr:export json --filter decision=blocked` - Filter by decision
- `/icr:export json --filter tool=Bash` - Filter by tool
- `/icr:export json --session <id>` - Export specific session
- `/icr:export json --date 2026-01-02` - Export specific date

## Output Formats

### JSON
Full receipt data with all fields preserved:
```json
{
  "exportedAt": "2026-01-02T15:30:00.000Z",
  "filterApplied": {"severity": "CRITICAL"},
  "receiptCount": 5,
  "receipts": [
    { ... full receipt data ... }
  ]
}
```

### CSV
Tabular format for spreadsheet analysis:
```csv
id,timestamp,session,tool,severity,confidence,decision,outcome
550e8400...,2026-01-02T10:00:00.000Z,abc123,Bash,CRITICAL,0.62,HUMAN_REVIEW,proceeded
...
```

## Output Location

Exports are saved to: `.claude/icr/exports/<timestamp>.<format>`

Example: `.claude/icr/exports/2026-01-02T153000Z.json`

## Filter Options

| Filter | Values | Example |
|--------|--------|---------|
| `severity` | LOW, MEDIUM, HIGH, CRITICAL | `--filter severity=HIGH` |
| `decision` | auto, ai, human, blocked | `--filter decision=blocked` |
| `tool` | Any tool name | `--filter tool=Bash` |
| `outcome` | proceeded, blocked, bypassed | `--filter outcome=bypassed` |

## Use Cases

- **Compliance**: Export records for audit trail documentation
- **Analysis**: Import into spreadsheets or BI tools
- **Backup**: Archive before cleanup or retention expiry
- **Debugging**: Share specific receipts for troubleshooting
