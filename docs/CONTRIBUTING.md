# Contributing to ICR

Thank you for your interest in contributing to ICR! This guide will help you get started with contributing to the project.

> **Acknowledgement**: ICR is inspired by the YouTube video ["The AI Failure Mode Nobody Warned You About (And how to prevent it from happening)"](https://www.youtube.com/watch?v=T74uZgfu6mU&t=11s). Before contributing, we recommend watching this video to understand the core problem ICR solves.

## Table of Contents

1. [Getting Started](#getting-started)
2. [Development Setup](#development-setup)
3. [Code Style Guidelines](#code-style-guidelines)
4. [Making Changes](#making-changes)
5. [Testing Your Changes](#testing-your-changes)
6. [Submitting Changes](#submitting-changes)
7. [Types of Contributions](#types-of-contributions)
8. [Getting Help](#getting-help)

---

## Getting Started

### Prerequisites

Before contributing, make sure you have:

1. **Git** installed and configured
2. **jq** installed (version 1.6 or higher)
3. **Claude Code** installed for testing
4. **ShellCheck** installed (optional, for linting)
5. A text editor with Bash and JSON support

### Understanding the Codebase

Before making changes, please read:

1. **[ARCHITECTURE.md](ARCHITECTURE.md)** - Understand the big picture
2. **[DEVELOPER_GUIDE.md](DEVELOPER_GUIDE.md)** - Learn implementation details
3. **[ICR_PLUGIN_SPEC.md](ICR_PLUGIN_SPEC.md)** - Full specification

### First-Time Contributors

Good first issues include:
- Adding new severity patterns
- Improving error messages
- Adding documentation
- Writing tests
- Fixing typos

---

## Development Setup

### Step 1: Clone the Repository

```bash
git clone <repository-url>
cd icr
```

### Step 2: Verify Prerequisites

```bash
# Check jq
jq --version
# Should output: jq-1.6 or higher

# Check ShellCheck (optional but recommended)
shellcheck --version
```

### Step 3: Make Scripts Executable

```bash
chmod +x scripts/*.sh
chmod +x scripts/lib/*.sh
```

### Step 4: Set Up for Testing

Create a symlink to your plugins directory:

```bash
# macOS/Linux
ln -s $(pwd) ~/.claude/plugins/icr-dev

# Or copy for testing
cp -r . ~/.claude/plugins/icr-dev
```

### Step 5: Verify Installation

Start Claude Code and run:

```bash
/icr:stats
```

You should see the statistics output.

---

## Code Style Guidelines

### Bash Scripts

#### File Header

Every script should start with:

```bash
#!/bin/bash
# Brief description of what this script does
# Additional context if needed

set -euo pipefail
```

#### Variable Naming

```bash
# Local variables: snake_case
local my_variable="value"

# Environment variables: UPPER_SNAKE_CASE
export ICR_CONFIG_PATH="/path/to/config"

# Constants (readonly): UPPER_SNAKE_CASE
readonly MAX_RETRIES=3
```

#### Function Naming

```bash
# Functions: snake_case
calculate_confidence() {
    # ...
}

# Private/internal functions: prefix with underscore
_internal_helper() {
    # ...
}
```

#### Quoting

Always quote variables to prevent word splitting:

```bash
# Good
echo "$my_variable"
local result="$other_variable"

# Bad
echo $my_variable
local result=$other_variable
```

#### Error Handling

```bash
# Use set -e to exit on errors
set -euo pipefail

# Check command success explicitly when needed
if ! result=$(some_command); then
    log_error "Command failed"
    return 1
fi

# Provide fallback for optional commands
value=$(risky_command 2>/dev/null || echo "default")
```

#### Comments

```bash
# Single-line comment for brief explanations

# Multi-line comments for complex logic:
# This section handles the edge case where
# the user has specified a custom threshold
# that conflicts with trust mode settings.

# TODO: Add feature X
# FIXME: Handle edge case Y
```

### JSON Files

#### Formatting

Use 2-space indentation:

```json
{
  "key": "value",
  "nested": {
    "inner": "value"
  },
  "array": [
    "item1",
    "item2"
  ]
}
```

#### Validation

All JSON files should be valid. Check with:

```bash
jq . filename.json > /dev/null
```

### Markdown Files

#### Command Documentation

Follow this structure:

```markdown
---
description: Brief description for help text
user_invocable: true
---

# Command Name

One paragraph explaining what the command does.

## Usage

- `/icr:command` - Basic usage
- `/icr:command arg` - With argument

## Examples

[Include practical examples]

## Notes

[Any important notes or warnings]
```

---

## Making Changes

### Step 1: Create a Branch

```bash
git checkout -b feature/my-feature
# or
git checkout -b fix/my-bugfix
```

### Step 2: Make Your Changes

Edit the relevant files. Keep changes focused - one feature or fix per branch.

### Step 3: Validate Your Changes

```bash
# Lint bash scripts
shellcheck scripts/*.sh
shellcheck scripts/lib/*.sh

# Validate JSON files
jq . config/defaults.json > /dev/null
jq . schemas/*.json > /dev/null

# Test individual scripts
echo '{"tool_name": "Bash"}' | bash scripts/lib/severity.sh
```

### Step 4: Update Documentation

If your changes affect user-facing behavior:
- Update the relevant command documentation in `commands/`
- Update `USER_GUIDE.md` if needed
- Update `DEVELOPER_GUIDE.md` if you changed implementation details
- Add an entry to `CHANGELOG.md`

### Step 5: Commit Your Changes

Write clear commit messages:

```bash
# Good
git commit -m "Add severity rule for 'sudo' commands

- Adds CRITICAL severity for Bash commands containing 'sudo'
- Updates defaults.json with new pattern
- Adds documentation in USER_GUIDE.md"

# Bad
git commit -m "fixed stuff"
```

---

## Testing Your Changes

### Manual Testing

#### Test Individual Components

```bash
# Test severity classification
echo '{"tool_name": "Bash", "tool_input": {"command": "sudo rm"}}' | \
  bash scripts/lib/severity.sh

# Expected output includes severity: "CRITICAL"
```

#### Test Full Flow

```bash
# Test the main hook
echo '{
  "tool_name": "Bash",
  "tool_input": {"command": "ls -la"},
  "session_id": "test-123",
  "user_prompt": "list files"
}' | bash scripts/pre-tool-check.sh
```

#### Test with Claude Code

1. Start Claude Code with your development plugin:
   ```bash
   claude --plugin-dir ./
   ```

2. Test various scenarios:
   - Low-risk actions (should auto-approve)
   - High-risk actions (should prompt)
   - Slash commands (`/icr:stats`, `/icr:receipts`)

### Automated Checks

Before submitting, run all checks:

```bash
# Create a simple test script
#!/bin/bash
set -e

echo "Linting scripts..."
shellcheck scripts/*.sh scripts/lib/*.sh

echo "Validating JSON..."
for f in config/*.json schemas/*.json; do
  jq . "$f" > /dev/null
  echo "  $f OK"
done

echo "Testing severity classification..."
result=$(echo '{"tool_name": "Read"}' | bash scripts/lib/severity.sh)
echo "$result" | jq -e '.severity == "LOW"' > /dev/null
echo "  Severity test OK"

echo "All checks passed!"
```

---

## Submitting Changes

### Before Submitting

Ensure:

- [ ] All scripts pass ShellCheck (or have documented exceptions)
- [ ] All JSON files are valid
- [ ] You've tested your changes manually
- [ ] Documentation is updated
- [ ] CHANGELOG.md has an entry for your change
- [ ] Commit messages are clear and descriptive

### Pull Request Guidelines

1. **Title**: Clear, concise description
   - Good: "Add CRITICAL severity for sudo commands"
   - Bad: "Fixed issue"

2. **Description**: Explain what and why
   ```markdown
   ## What
   Added automatic CRITICAL classification for Bash commands containing 'sudo'.

   ## Why
   sudo commands can make system-wide changes and should always require human review.

   ## Testing
   - Tested with `echo '{"tool_name": "Bash", "tool_input": {"command": "sudo apt install"}}' | bash scripts/lib/severity.sh`
   - Verified CRITICAL severity is returned

   ## Documentation
   - Updated USER_GUIDE.md with new pattern
   - Added CHANGELOG entry
   ```

3. **Keep it focused**: One feature/fix per PR

---

## Types of Contributions

### Bug Fixes

1. Describe the bug in an issue first
2. Reference the issue in your PR
3. Add a test case that would have caught the bug

### New Features

1. Discuss the feature in an issue first
2. Get agreement on the approach
3. Implement with tests and documentation

### Documentation

- Fix typos or unclear explanations
- Add examples
- Improve tutorials
- Translate documentation

### New Severity Patterns

Add to `config/defaults.json`:

```json
{
  "severity": {
    "userRules": [
      {
        "pattern": "ToolName",
        "condition": "args.property === 'dangerous'",
        "severity": "CRITICAL",
        "reason": "Why this pattern is critical"
      }
    ]
  }
}
```

### New Commands

1. Create `commands/mycommand.md`
2. Add to `plugin.json`
3. Document in `USER_GUIDE.md`
4. Add to `CHANGELOG.md`

---

## Getting Help

### Questions?

- Check existing documentation first
- Look at similar code in the codebase
- Ask in project discussions/issues

### Found a Bug?

1. Check if it's already reported
2. Create a new issue with:
   - Steps to reproduce
   - Expected behavior
   - Actual behavior
   - Environment details

### Have a Feature Idea?

1. Check if it's already proposed
2. Create an issue describing:
   - The problem you're solving
   - Your proposed solution
   - Alternatives considered

---

## Code of Conduct

- Be respectful and inclusive
- Focus on constructive feedback
- Help others learn
- Assume good intentions

---

## Recognition

Contributors are recognized in:
- CHANGELOG.md for each release
- Contributors list in README.md

Thank you for contributing to ICR!
