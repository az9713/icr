# Changelog

All notable changes to the ICR plugin will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

> **Acknowledgement**: This project is inspired by the YouTube video ["The AI Failure Mode Nobody Warned You About (And how to prevent it from happening)"](https://www.youtube.com/watch?v=T74uZgfu6mU&t=11s).

---

## [1.0.0] - 2026-01-02

Initial release of the ICR (Intent-Check-Receipt) plugin, inspired by the ["AI Failure Mode" video](https://www.youtube.com/watch?v=T74uZgfu6mU&t=11s) that identifies the critical "intent problem" in AI agents.

### Added

#### Core Components
- Intent document generation with 7 structured fields
- Severity classification (3-layer: static rules, metadata inference, user rules)
- Confidence scoring (4 weighted signals: ambiguity, distance, historical, uncertainty)
- Decision tree routing (AUTO_APPROVE, AI_REVIEW, HUMAN_REVIEW)
- Receipt logging with full audit trail

#### Hooks
- PreToolUse hook for intercepting tool calls
- PermissionRequest hook for augmenting permission dialogs
- SubagentStop hook for reviewing multi-step subagent work
- Status line integration with configurable verbosity

#### Slash Commands
- `/icr:receipts` - View receipt history
- `/icr:config` - View/edit configuration
- `/icr:check` - Manual check trigger
- `/icr:trust` - Trust mode toggle
- `/icr:audit` - Deep receipt analysis
- `/icr:export` - Export receipts (JSON/CSV)
- `/icr:stats` - Session statistics
- `/icr:debug` - Confidence calculation debugging
- `/icr:simulate` - Dry-run intent check

#### Skills
- Intent analysis skill for AI-invocable interpretation

#### Configuration
- Conservative default thresholds
- Configurable severity rules
- Adjustable confidence weights
- Exclusion lists for low-risk tools
- Trust mode with CRITICAL protection
- Receipt retention and rotation policies

#### Prompts
- Intent generation prompt template
- Self-critique prompt for AI review
- Devil's advocate prompt for safety review

#### Schemas
- Configuration validation schema
- Receipt format schema
- Intent document schema

### Security
- CRITICAL severity never auto-approves (threshold > 1.0)
- Trust mode preserves CRITICAL reviews by default
- Full bypass logging with explicit acknowledgment
- Checkpoint integration for rollback support

### Notes
- Specification created through exhaustive interview process
- Designed for Claude Code plugin architecture
- Shell-based implementation with jq for JSON processing
