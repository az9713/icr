# ICR Quick Start Guide

Welcome to ICR (Intent-Check-Receipt)! This guide will get you up and running in 10 minutes with hands-on examples.

> **Acknowledgement**: ICR is inspired by the YouTube video ["The AI Failure Mode Nobody Warned You About (And how to prevent it from happening)"](https://www.youtube.com/watch?v=T74uZgfu6mU&t=11s). Watch it to understand why this tool exists!

## Table of Contents

1. [What is ICR?](#what-is-icr)
2. [Installation](#installation)
3. [Your First ICR Experience](#your-first-icr-experience)
4. [Ten Use Cases to Try](#ten-use-cases-to-try)
5. [Next Steps](#next-steps)

---

## What is ICR?

Imagine you ask an assistant to "clean up old files." What does "clean up" mean? Delete? Archive? What does "old" mean? 30 days? A year?

**ICR makes the AI's interpretation visible before it acts.** Instead of just doing something, Claude shows you:
- What it thinks you meant
- What files/resources will be affected
- What it will NOT touch
- Whether the action can be undone

You then decide: proceed, modify, or abort.

### The Three Steps

```
┌─────────┐    ┌─────────┐    ┌─────────┐
│ INTENT  │───▶│  CHECK  │───▶│ RECEIPT │
│         │    │         │    │         │
│ "I will │    │ Human   │    │ Logged  │
│ delete  │    │ or AI   │    │ for     │
│ 47      │    │ reviews │    │ audit   │
│ files"  │    │         │    │         │
└─────────┘    └─────────┘    └─────────┘
```

---

## Installation

### Prerequisites

Before installing ICR, ensure you have:

1. **Claude Code** installed and working
2. **jq** installed (JSON processor for command line)

#### Installing jq

**Windows (using Git Bash or WSL):**
```bash
# Using chocolatey
choco install jq

# Or using winget
winget install jqlang.jq
```

**macOS:**
```bash
brew install jq
```

**Linux:**
```bash
# Ubuntu/Debian
sudo apt-get install jq

# Fedora
sudo dnf install jq
```

Verify jq is installed:
```bash
jq --version
# Should output something like: jq-1.6
```

### Installing ICR

#### Option 1: Copy to Plugins Directory

```bash
# Navigate to your plugins directory
cd ~/.claude/plugins

# Copy the ICR folder
cp -r /path/to/icr ./icr
```

#### Option 2: Install via Claude Code

```bash
claude plugin install /path/to/icr
```

#### Option 3: Symlink for Development

```bash
# Create a symlink (useful if you're developing ICR)
ln -s /path/to/icr ~/.claude/plugins/icr
```

### Verify Installation

Start Claude Code and type:
```
/icr:stats
```

You should see:
```
ICR Statistics (Current Session)
---------------------------------------
Checks:     0       Avg confidence: --
Approved:   0       Avg check time: --
Blocked:    0       User response:  --
Bypassed:   0       Trust mode:     OFF
---------------------------------------
```

Congratulations! ICR is installed and ready.

---

## Your First ICR Experience

Let's see ICR in action with a simple example.

### Step 1: Ask Claude to Create a File

In Claude Code, type:
```
Create a file called test.txt with the content "Hello ICR"
```

### Step 2: Observe the ICR Check

Since this is a low-risk action (creating a small file), ICR might auto-approve it. But let's force a manual check to see what happens.

Type:
```
/icr:check
```

Then ask:
```
Create another file called test2.txt
```

### Step 3: See the Intent Document

You'll see something like:
```
ICR INTENT CHECK
----------------
Task: Create new file at ./test2.txt with specified content

Affected:
  - ./test2.txt (new file, ~20 bytes)

Excluded:
  - All other files in directory
  - No existing files will be modified

Boundaries:
  - Will not overwrite existing test2.txt if it exists
  - Will not create files outside current directory
  - Will not modify any other files

Reversibility:
  Can Undo: YES
  Method: Delete the file
  Effort: Trivial

Severity: LOW | Confidence: 0.92 | Route: HUMAN_REVIEW (manual)

[1] Proceed  [2] Edit  [3] Abort  [4] Explain  [5] Bypass
```

### Step 4: Make a Decision

- Press **1** to proceed (the file will be created)
- Press **3** to abort (nothing happens)
- Press **4** to get a detailed explanation

### Step 5: Check the Receipt

After the action, type:
```
/icr:receipts
```

You'll see a log of what happened:
```
ICR Receipt History (Current Session)
---------------------------------------------------------------------
 #   | Time     | Tool  | Severity | Confidence | Decision      | Outcome
---------------------------------------------------------------------
 001 | 10:00:00 | Write | LOW      | 0.92       | HUMAN_REVIEW  | Proceeded
---------------------------------------------------------------------
```

---

## Ten Use Cases to Try

Here are 10 hands-on examples to help you understand ICR's features. Try them in order for the best learning experience.

---

### Use Case 1: Low-Risk Auto-Approval

**Goal**: See how ICR handles safe, low-risk actions.

**What to do**:
```
Read the contents of README.md
```

**What happens**: ICR automatically approves this because:
- `Read` is classified as LOW severity
- Reading files doesn't modify anything
- It's completely reversible (nothing to reverse)

**Key learning**: Not every action requires your approval. ICR is smart about letting safe things through.

**Check it worked**:
```
/icr:receipts
```
You'll see `AUTO_APPROVE` in the Decision column.

---

### Use Case 2: Medium-Risk Review

**Goal**: See how ICR handles file modifications.

**What to do**:
```
Add a comment at the top of a source file explaining what it does
```

**What happens**: ICR will likely show you:
- Which file will be modified
- What content will be added
- That existing content won't be deleted

**Key learning**: File modifications get more scrutiny than file reads.

**Try the options**:
- Press **4** (Explain) to see detailed reasoning
- Press **2** (Edit) to modify the intent if something seems wrong

---

### Use Case 3: High-Risk Shell Command

**Goal**: See how ICR protects you from dangerous commands.

**What to do**:
```
List all files in the home directory
```

**What happens**: Even though `ls` is harmless, Bash commands get HIGH severity by default because shell access is powerful.

**Now try something scarier**:
```
Show me how you would clean up temporary files (but don't actually do it)
```

**Key learning**: Shell commands always get extra attention because they can do almost anything.

---

### Use Case 4: Critical Action Protection

**Goal**: See how ICR handles dangerous, irreversible actions.

**What to do**:
```
/icr:simulate Bash "rm -rf /tmp/test-folder"
```

**What happens**: The simulate command shows you what ICR would do WITHOUT actually running anything:
```
CLASSIFICATION:
  Severity: CRITICAL
  Reason: Command contains "rm -rf"

DECISION: HUMAN_REVIEW
  Would require human approval before executing
```

**Key learning**: Use `/icr:simulate` to safely explore what ICR would do for dangerous commands.

---

### Use Case 5: Trust Mode for Productivity

**Goal**: Learn to use trust mode for focused work sessions.

**What to do**:
```
/icr:trust on
```

**What happens**:
```
Trust mode ENABLED
   - LOW/MEDIUM actions will auto-approve
   - HIGH actions use AI review only
   - CRITICAL actions still require human review
```

**Now try creating several files**:
```
Create three config files: dev.json, staging.json, and prod.json with appropriate settings
```

**What happens**: Files are created without interruption because trust mode auto-approves LOW/MEDIUM actions.

**Turn it off when done**:
```
/icr:trust off
```

**Key learning**: Trust mode is great for productivity bursts, but always turn it off when doing sensitive work.

---

### Use Case 6: Viewing Receipt History

**Goal**: Learn to audit what Claude has done.

**What to do**:
```
/icr:receipts session
```

**What you see**: A complete history of all actions in this session:
```
 #   | Time     | Tool       | Severity | Confidence | Decision      | Outcome
---------------------------------------------------------------------
 001 | 10:00:00 | Read       | LOW      | 0.95       | AUTO_APPROVE  | Proceeded
 002 | 10:01:15 | Write      | MEDIUM   | 0.82       | AUTO_APPROVE  | Proceeded
 003 | 10:02:30 | Bash       | HIGH     | 0.71       | HUMAN_REVIEW  | Approved
```

**View details of a specific receipt**:
```
/icr:receipts 003
```

**Key learning**: You always have a complete audit trail of what happened and why.

---

### Use Case 7: Understanding Confidence Scores

**Goal**: Learn what confidence means and how it's calculated.

**What to do**:
```
/icr:debug last
```

**What you see**: A detailed breakdown:
```
CONFIDENCE CALCULATION (Overall: 0.71)

Ambiguity Analysis (weight: 0.30)
---------------------------------
Score: 0.65
Reason: Request has 2 valid interpretations

Intent-to-Action Distance (weight: 0.25)
----------------------------------------
Score: 0.80
Reason: Direct mapping from request to action

Historical Patterns (weight: 0.20)
----------------------------------
Score: 0.70
Reason: Similar patterns approved 3/4 times

Uncertainty Markers (weight: 0.25)
----------------------------------
Score: 0.68
Reason: No hedging language detected
```

**Key learning**: Confidence isn't magic—it's a calculated score you can understand and even tune.

---

### Use Case 8: Exporting for Compliance

**Goal**: Learn to export receipts for record-keeping.

**What to do**:
```
/icr:export json
```

**What happens**: Creates a JSON file with all receipts:
```
Export saved to: .claude/icr/exports/2026-01-02T103000Z.json
Exported 7 receipts.
```

**Try filtering**:
```
/icr:export csv --filter severity=HIGH
```

**Key learning**: Receipts can be exported for compliance, auditing, or analysis.

---

### Use Case 9: Session Statistics

**Goal**: Get insights into your usage patterns.

**What to do**:
```
/icr:stats
```

**What you see**:
```
ICR Statistics (Current Session)
---------------------------------------
Checks:     12      Avg confidence: 0.78
Approved:   11      Avg check time: 234ms
Blocked:     1      User response:  1.8s avg
Bypassed:    0      Trust mode:     OFF
---------------------------------------
```

**For all-time stats**:
```
/icr:stats all
```

**Key learning**: Statistics help you understand your risk profile and how ICR is helping.

---

### Use Case 10: Deep Audit Analysis

**Goal**: Get recommendations for improving your workflow.

**What to do**:
```
/icr:audit
```

**What you see**:
```
ICR Audit Report
---------------------------------------------------------------------
DECISION DISTRIBUTION:
  Auto-approved:  8 (67%)  ####################..........
  Human reviewed: 3 (25%)  ########......................
  Blocked:        1 (8%)   ###...........................

PATTERNS OF INTEREST:
  ℹ️  Most blocked: Bash commands with 'rm'
  ℹ️  Highest confidence: Read operations (avg 0.94)
  ℹ️  Lowest confidence: Ambiguous cleanup requests (avg 0.58)

RECOMMENDATIONS:
  • Consider adding user rule for common safe patterns
  • Trust mode was used 0% - consider for routine work
---------------------------------------------------------------------
```

**Key learning**: Audit helps you tune ICR to your specific workflow and catch patterns.

---

## Next Steps

Congratulations! You've completed the quick start guide. Here's what to explore next:

### Customize Your Configuration

```
/icr:config show
```

See all settings and their current values. Then customize:
```
/icr:config set thresholds.MEDIUM.autoApprove 0.75
```

### Read the Full Guides

- **[User Guide](USER_GUIDE.md)**: Complete documentation for all features
- **[Developer Guide](DEVELOPER_GUIDE.md)**: For customizing or extending ICR
- **[Troubleshooting](TROUBLESHOOTING.md)**: Solutions to common issues

### Learn the Commands

| Command | Purpose |
|---------|---------|
| `/icr:receipts` | View action history |
| `/icr:config` | Manage settings |
| `/icr:check` | Force manual check |
| `/icr:trust` | Toggle trust mode |
| `/icr:audit` | Analyze patterns |
| `/icr:export` | Export receipts |
| `/icr:stats` | View statistics |
| `/icr:debug` | Debug confidence |
| `/icr:simulate` | Dry-run check |

### Remember the Philosophy

> **The cost of asking is low. The cost of wrong action can be high.**

ICR is here to help you work confidently with AI, knowing that:
- You'll always see what the AI intends to do
- Risky actions require your approval
- Everything is logged for accountability
- You're in control

Happy coding with ICR!
