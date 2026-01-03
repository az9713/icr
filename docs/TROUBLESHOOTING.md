# ICR Troubleshooting Guide

This guide helps you diagnose and fix common issues with the ICR plugin.

> **Acknowledgement**: ICR is inspired by the YouTube video ["The AI Failure Mode Nobody Warned You About (And how to prevent it from happening)"](https://www.youtube.com/watch?v=T74uZgfu6mU&t=11s). Understanding the "intent problem" described in this video helps contextualize why ICR exists and why it's worth troubleshooting!

## Table of Contents

1. [Installation Issues](#installation-issues)
2. [Plugin Not Loading](#plugin-not-loading)
3. [Hooks Not Working](#hooks-not-working)
4. [Commands Not Found](#commands-not-found)
5. [JSON/jq Errors](#jsonjq-errors)
6. [Permission Errors](#permission-errors)
7. [Receipt Issues](#receipt-issues)
8. [Configuration Problems](#configuration-problems)
9. [Performance Issues](#performance-issues)
10. [Getting More Help](#getting-more-help)

---

## Installation Issues

### Problem: "jq: command not found"

**Symptoms:**
- Scripts fail with "jq: command not found"
- ICR checks don't run

**Solution:**

Install jq for your platform:

**Windows (Git Bash):**
```bash
# Using Chocolatey
choco install jq

# Using winget
winget install jqlang.jq

# Verify installation
jq --version
```

**macOS:**
```bash
brew install jq
jq --version
```

**Linux (Ubuntu/Debian):**
```bash
sudo apt-get update
sudo apt-get install jq
jq --version
```

**Linux (Fedora/RHEL):**
```bash
sudo dnf install jq
jq --version
```

After installation, restart your terminal and Claude Code.

---

### Problem: "Plugin directory not found"

**Symptoms:**
- Claude Code doesn't recognize ICR commands
- `/icr:stats` returns "Unknown command"

**Solution:**

1. **Check plugin location:**
   ```bash
   # Plugin should be in one of these locations:
   ls ~/.claude/plugins/icr
   # or
   ls ./.claude-plugins/icr
   ```

2. **Verify plugin.json exists:**
   ```bash
   cat ~/.claude/plugins/icr/.claude-plugin/plugin.json
   ```

3. **If using symlink, verify it's valid:**
   ```bash
   ls -la ~/.claude/plugins/icr
   # Should show the symlink target
   ```

4. **Reinstall if necessary:**
   ```bash
   rm -rf ~/.claude/plugins/icr
   cp -r /path/to/icr ~/.claude/plugins/icr
   ```

---

## Plugin Not Loading

### Problem: "ICR commands available but not working"

**Symptoms:**
- `/icr:stats` shows empty or errors
- Hooks don't trigger

**Solution:**

1. **Check for syntax errors in plugin.json:**
   ```bash
   jq . ~/.claude/plugins/icr/.claude-plugin/plugin.json
   ```

   If this fails, there's a JSON syntax error. Check for:
   - Missing commas
   - Missing quotes
   - Trailing commas (not allowed in JSON)

2. **Verify scripts are executable:**
   ```bash
   chmod +x ~/.claude/plugins/icr/scripts/*.sh
   chmod +x ~/.claude/plugins/icr/scripts/lib/*.sh
   ```

3. **Test a script directly:**
   ```bash
   echo '{"tool_name": "Read"}' | bash ~/.claude/plugins/icr/scripts/lib/severity.sh
   ```

---

### Problem: "Bash script errors on Windows"

**Symptoms:**
- Scripts fail with syntax errors
- `\r` or carriage return issues

**Solution:**

Windows line endings (CRLF) can break Bash scripts.

1. **Convert to Unix line endings:**
   ```bash
   # Using dos2unix
   dos2unix scripts/*.sh
   dos2unix scripts/lib/*.sh

   # Or using sed
   sed -i 's/\r$//' scripts/*.sh
   sed -i 's/\r$//' scripts/lib/*.sh
   ```

2. **Configure Git to not convert line endings:**
   ```bash
   git config core.autocrlf false
   ```

---

## Hooks Not Working

### Problem: "PreToolUse hook not triggering"

**Symptoms:**
- Actions proceed without ICR checks
- No receipts being created

**Solution:**

1. **Verify hooks.json is valid:**
   ```bash
   jq . ~/.claude/plugins/icr/hooks/hooks.json
   ```

2. **Check hook paths are correct:**
   ```bash
   cat ~/.claude/plugins/icr/hooks/hooks.json
   # Should show paths like:
   # ${CLAUDE_PLUGIN_ROOT}/scripts/pre-tool-check.sh
   ```

3. **Verify the script exists and is executable:**
   ```bash
   ls -la ~/.claude/plugins/icr/scripts/pre-tool-check.sh
   ```

4. **Test the hook script directly:**
   ```bash
   echo '{
     "tool_name": "Bash",
     "tool_input": {"command": "ls"},
     "session_id": "test"
   }' | bash ~/.claude/plugins/icr/scripts/pre-tool-check.sh
   ```

---

### Problem: "Tool is excluded but shouldn't be"

**Symptoms:**
- Certain tools never trigger ICR checks

**Solution:**

Check the exclude list in configuration:

```bash
# View current config
cat ~/.claude/icr/config.json | jq '.hooks.preToolUse.excludeTools'

# Or check defaults
cat ~/.claude/plugins/icr/config/defaults.json | jq '.hooks.preToolUse.excludeTools'
```

To remove a tool from exclusion:

```bash
# Via command
/icr:config set hooks.preToolUse.excludeTools ["Read", "Glob", "Grep"]
```

Or edit `~/.claude/icr/config.json`:
```json
{
  "hooks": {
    "preToolUse": {
      "excludeTools": ["Read", "Glob", "Grep"]
    }
  }
}
```

---

## Commands Not Found

### Problem: "/icr:* command not found"

**Symptoms:**
- Commands return "Unknown command" or similar

**Solution:**

1. **Verify commands are registered in plugin.json:**
   ```bash
   jq '.commands' ~/.claude/plugins/icr/.claude-plugin/plugin.json
   ```

2. **Check command files exist:**
   ```bash
   ls ~/.claude/plugins/icr/commands/
   ```

3. **Verify command file format:**
   ```bash
   head -10 ~/.claude/plugins/icr/commands/receipts.md
   # Should start with YAML frontmatter:
   # ---
   # description: View ICR receipt history
   # user_invocable: true
   # ---
   ```

4. **Restart Claude Code** after fixing.

---

## JSON/jq Errors

### Problem: "parse error: Invalid numeric literal"

**Symptoms:**
- Scripts fail with JSON parse errors
- Garbled output

**Solution:**

This usually means malformed JSON. Debug by:

1. **Check the input:**
   ```bash
   # Save input to file
   echo '<your input>' > /tmp/test.json

   # Validate
   jq . /tmp/test.json
   ```

2. **Common JSON mistakes:**
   - Missing quotes around strings: `{key: "value"}` → `{"key": "value"}`
   - Trailing commas: `{"a": 1,}` → `{"a": 1}`
   - Single quotes: `{'key': 'value'}` → `{"key": "value"}`

3. **Check script output:**
   ```bash
   bash scripts/lib/severity.sh <<< '{"tool_name": "Bash"}' 2>&1 | head -20
   ```

---

### Problem: "jq: error: ... is not defined"

**Symptoms:**
- jq fails with undefined variable errors

**Solution:**

Check jq syntax in the script. Common issues:

```bash
# Wrong: Shell variable in jq string
jq ".field == $my_var"

# Right: Use --arg
jq --arg v "$my_var" '.field == $v'

# Wrong: Accessing possibly-null field
jq '.field.nested'

# Right: Use optional operator
jq '.field.nested // "default"'
```

---

## Permission Errors

### Problem: "Permission denied" when running scripts

**Symptoms:**
- Scripts fail with "Permission denied"
- Hook execution fails

**Solution:**

1. **Make scripts executable:**
   ```bash
   chmod +x ~/.claude/plugins/icr/scripts/*.sh
   chmod +x ~/.claude/plugins/icr/scripts/lib/*.sh
   ```

2. **Check file ownership:**
   ```bash
   ls -la ~/.claude/plugins/icr/scripts/
   ```

3. **If in restricted environment, run explicitly:**
   ```bash
   bash ~/.claude/plugins/icr/scripts/pre-tool-check.sh
   ```

---

### Problem: "Cannot write to receipts directory"

**Symptoms:**
- Receipts not being saved
- Errors about write permissions

**Solution:**

1. **Check directory permissions:**
   ```bash
   ls -la ~/.claude/icr/
   ```

2. **Create directory with correct permissions:**
   ```bash
   mkdir -p ~/.claude/icr/receipts
   chmod 755 ~/.claude/icr/receipts
   ```

3. **Check disk space:**
   ```bash
   df -h ~/.claude/
   ```

---

## Receipt Issues

### Problem: "Receipts not being saved"

**Symptoms:**
- `/icr:receipts` shows nothing
- No files in receipts directory

**Solution:**

1. **Check receipts directory exists:**
   ```bash
   ls -la ~/.claude/icr/receipts/
   ```

2. **Check for write errors in log:**
   ```bash
   cat ~/.claude/icr/errors.log
   ```

3. **Verify receipt creation manually:**
   ```bash
   # Trigger a check
   /icr:check

   # Then do something (like ask Claude to create a file)

   # Check if receipt was created
   ls -la ~/.claude/icr/receipts/$(date +%Y-%m-%d)/
   ```

4. **Test receipt script:**
   ```bash
   echo '{
     "session_id": "test",
     "tool_name": "Test",
     "classification": {"severity": "LOW"},
     "decision": {"route": "AUTO_APPROVE"}
   }' | bash ~/.claude/plugins/icr/scripts/lib/receipt.sh create
   ```

---

### Problem: "Receipts taking too much disk space"

**Symptoms:**
- Large receipts directory
- Disk space warnings

**Solution:**

1. **Check retention settings:**
   ```bash
   jq '.receipts.retentionDays' ~/.claude/icr/config.json
   ```

2. **Reduce retention period:**
   ```bash
   /icr:config set receipts.retentionDays 30
   ```

3. **Manually clean old receipts:**
   ```bash
   # Remove receipts older than 30 days
   find ~/.claude/icr/receipts -type d -mtime +30 -exec rm -rf {} +
   ```

4. **Export and archive before cleanup:**
   ```bash
   /icr:export json
   ```

---

## Configuration Problems

### Problem: "Configuration changes not taking effect"

**Symptoms:**
- Changed settings but behavior unchanged

**Solution:**

1. **Check if config file exists:**
   ```bash
   ls -la ~/.claude/icr/config.json
   ```

2. **Validate config JSON:**
   ```bash
   jq . ~/.claude/icr/config.json
   ```

3. **Check config is being loaded:**
   ```bash
   # Enable debug logging
   export DEBUG=1

   # Run a script
   echo '{"tool_name": "Bash"}' | bash ~/.claude/plugins/icr/scripts/lib/severity.sh
   ```

4. **Restart Claude Code** after config changes.

---

### Problem: "Reset configuration to defaults"

**Symptoms:**
- Configuration is broken
- Need to start fresh

**Solution:**

```bash
# Remove user config
rm ~/.claude/icr/config.json

# ICR will use defaults from:
# ~/.claude/plugins/icr/config/defaults.json

# Restart Claude Code
```

---

## Performance Issues

### Problem: "ICR checks are slow"

**Symptoms:**
- Noticeable delay before actions
- Timeout errors

**Solution:**

1. **Check if DEBUG mode is on:**
   ```bash
   echo $DEBUG
   # Should be empty or 0
   unset DEBUG
   ```

2. **Check receipts directory size:**
   ```bash
   du -sh ~/.claude/icr/receipts/
   ```

   If very large, reduce retention or archive old receipts.

3. **Exclude low-risk tools:**
   ```bash
   /icr:config set hooks.preToolUse.excludeTools ["Read", "Glob", "Grep", "Ls", "WebFetch"]
   ```

4. **Use trust mode for routine work:**
   ```bash
   /icr:trust on
   ```

---

### Problem: "Too many prompts interrupting workflow"

**Symptoms:**
- Constant human review prompts
- Workflow feels slow

**Solution:**

1. **Adjust thresholds for your needs:**
   ```bash
   # More permissive for MEDIUM severity
   /icr:config set thresholds.MEDIUM.autoApprove 0.60

   # More permissive for HIGH severity
   /icr:config set thresholds.HIGH.autoApprove 0.80
   ```

2. **Enable trust mode for focused work:**
   ```bash
   /icr:trust on
   # Remember to turn off when done
   /icr:trust off
   ```

3. **Exclude more tools:**
   ```bash
   /icr:config set hooks.preToolUse.excludeTools ["Read", "Glob", "Grep", "Ls", "Write", "Edit"]
   ```

---

## Getting More Help

### Enable Debug Logging

```bash
export DEBUG=1
# Run your commands
# Check output for detailed logging
```

### Check Error Log

```bash
cat ~/.claude/icr/errors.log
```

### Test Components Individually

```bash
# Test severity
echo '{"tool_name": "Bash", "tool_input": {"command": "ls"}}' | \
  bash scripts/lib/severity.sh

# Test decision
bash scripts/lib/decision.sh "HIGH" "0.65" '{}' '{}' "false"

# Test receipt creation
echo '{"session_id": "test", "tool_name": "Test"}' | \
  bash scripts/lib/receipt.sh create
```

### Verify All Files Are Present

```bash
# List all expected files
find ~/.claude/plugins/icr -type f | sort
```

### Report an Issue

If you can't solve the problem:

1. Note your environment:
   - Operating system and version
   - jq version (`jq --version`)
   - Claude Code version
   - Bash version (`bash --version`)

2. Collect debug info:
   ```bash
   export DEBUG=1
   # Reproduce the issue
   # Copy the output
   ```

3. Include the error log:
   ```bash
   cat ~/.claude/icr/errors.log
   ```

4. Create an issue with all this information.

---

## Quick Reference

| Problem | Quick Fix |
|---------|-----------|
| jq not found | Install jq for your platform |
| Scripts not running | `chmod +x scripts/*.sh scripts/lib/*.sh` |
| Commands not found | Restart Claude Code |
| Config not working | Validate JSON: `jq . config.json` |
| Too many prompts | Enable trust mode: `/icr:trust on` |
| Slow performance | Reduce receipts retention |
| Windows line endings | Run `dos2unix scripts/*.sh` |
