---
description: View or edit ICR configuration
user_invocable: true
---

# ICR Configuration

Manage ICR plugin settings.

## Usage

- `/icr:config` or `/icr:config show` - Display current configuration
- `/icr:config edit` - Open configuration file in editor
- `/icr:config reset` - Reset to default configuration
- `/icr:config set <key> <value>` - Set a specific configuration value

## Configuration Sections

### Severity Classification
- `severity.staticRules` - Built-in tool severity mappings
- `severity.userRules` - Custom pattern-based rules

### Confidence Scoring
- `confidence.weights` - Component weights (ambiguity, distance, historical, uncertainty)

### Decision Thresholds
- `thresholds.LOW/MEDIUM/HIGH/CRITICAL` - Auto-approve and AI review thresholds per severity

### Hook Settings
- `hooks.preToolUse.excludeTools` - Tools to skip checking
- `hooks.preToolUse.includeTools` - Tools to check (if non-empty, only these)

### Receipt Options
- `receipts.retentionDays` - How long to keep receipts
- `receipts.rotationPolicy` - When to create new receipt files

## Examples

```bash
# Set HIGH severity auto-approve threshold
/icr:config set thresholds.HIGH.autoApprove 0.85

# Exclude additional tools from checks
/icr:config set hooks.preToolUse.excludeTools ["Read", "Glob", "Grep", "Ls", "WebFetch"]

# Enable trust mode for CRITICAL
/icr:config set bypass.trustModeForCritical true
```

## Configuration Files

- Default config: `icr/config/defaults.json`
- User overrides: `.claude/icr/config.json`

When showing configuration, highlight non-default values and explain what each setting controls.
