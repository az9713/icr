#!/bin/bash
# ICR Checkpoint Manager
# Integrates with Claude Code's checkpoint system for safe rollback
# Creates checkpoints before HIGH/CRITICAL actions

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default state file location
STATE_FILE="${ICR_STATE_FILE:-.claude/icr/session-state.json}"

# Initialize state file if needed
init_state() {
    local state_dir
    state_dir=$(dirname "$STATE_FILE")

    mkdir -p "$state_dir"

    if [[ ! -f "$STATE_FILE" ]]; then
        cat > "$STATE_FILE" <<EOF
{
    "version": "1.0.0",
    "sessionId": null,
    "checkpoints": [],
    "lastCheckpointId": null,
    "trustModeEnabled": false,
    "manualCheckNext": false,
    "stats": {
        "checkpointsCreated": 0,
        "checkpointsRestored": 0
    }
}
EOF
    fi
}

# Check if checkpoint should be created based on severity and config
should_create_checkpoint() {
    local severity="$1"
    local config="${2:-{}}"

    # Check if checkpoints are enabled
    local enabled
    enabled=$(echo "$config" | jq -r '.checkpoints.enabled // true')

    if [[ "$enabled" != "true" ]]; then
        echo "false"
        return
    fi

    case "$severity" in
        CRITICAL)
            local on_critical
            on_critical=$(echo "$config" | jq -r '.checkpoints.createOnCritical // true')
            echo "$on_critical"
            ;;
        HIGH)
            local on_high
            on_high=$(echo "$config" | jq -r '.checkpoints.createOnHighSeverity // true')
            echo "$on_high"
            ;;
        MEDIUM)
            local on_medium
            on_medium=$(echo "$config" | jq -r '.checkpoints.createOnMedium // false')
            echo "$on_medium"
            ;;
        LOW)
            echo "false"
            ;;
        *)
            echo "false"
            ;;
    esac
}

# Generate checkpoint label
generate_checkpoint_label() {
    local tool_name="$1"
    local severity="$2"
    local task_summary="${3:-}"

    local label="ICR: Before $tool_name"

    if [[ -n "$task_summary" ]]; then
        # Truncate task summary to 50 chars
        local short_summary
        short_summary=$(echo "$task_summary" | head -c 50)
        label="$label - $short_summary"
    fi

    if [[ "$severity" == "CRITICAL" ]]; then
        label="[CRITICAL] $label"
    fi

    echo "$label"
}

# Create a checkpoint
# Note: This outputs the checkpoint request for Claude Code to handle
# In actual use, Claude Code would intercept this and create the checkpoint
create_checkpoint() {
    local tool_name="$1"
    local severity="$2"
    local receipt_id="$3"
    local config="${4:-{}}"
    local task_summary="${5:-}"

    init_state

    # Check if we should create a checkpoint
    local should_create
    should_create=$(should_create_checkpoint "$severity" "$config")

    if [[ "$should_create" != "true" ]]; then
        echo '{"created": false, "reason": "Checkpoint not required for this severity"}'
        return 0
    fi

    # Generate label
    local label
    label=$(generate_checkpoint_label "$tool_name" "$severity" "$task_summary")

    # Generate checkpoint ID (will be replaced by actual ID from Claude Code)
    local checkpoint_id
    checkpoint_id="chk-$(date +%s)-$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' ')"

    local timestamp
    timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")

    # Record checkpoint in state
    local current_state
    current_state=$(cat "$STATE_FILE")

    local checkpoint_entry
    checkpoint_entry=$(cat <<EOF
{
    "checkpointId": "$checkpoint_id",
    "label": "$label",
    "receiptId": "$receipt_id",
    "toolName": "$tool_name",
    "severity": "$severity",
    "created": "$timestamp",
    "restored": false,
    "restoredAt": null
}
EOF
)

    local updated_state
    updated_state=$(echo "$current_state" | jq \
        --argjson entry "$checkpoint_entry" \
        --arg id "$checkpoint_id" \
        '
        .checkpoints = (.checkpoints + [$entry]) |
        .lastCheckpointId = $id |
        .stats.checkpointsCreated = (.stats.checkpointsCreated + 1)
        ')

    echo "$updated_state" > "$STATE_FILE"

    # Return checkpoint creation request for Claude Code
    cat <<EOF
{
    "created": true,
    "checkpointId": "$checkpoint_id",
    "label": "$label",
    "receiptId": "$receipt_id",
    "request": {
        "action": "createCheckpoint",
        "label": "$label"
    }
}
EOF
}

# Link checkpoint to receipt after creation
link_checkpoint_to_receipt() {
    local checkpoint_id="$1"
    local receipt_path="$2"
    local config="${3:-{}}"

    local link_enabled
    link_enabled=$(echo "$config" | jq -r '.checkpoints.linkToReceipts // true')

    if [[ "$link_enabled" != "true" ]]; then
        echo '{"linked": false, "reason": "Linking disabled in config"}'
        return 0
    fi

    if [[ ! -f "$receipt_path" ]]; then
        echo '{"linked": false, "reason": "Receipt file not found"}'
        return 1
    fi

    # Update receipt with checkpoint ID
    local receipt
    receipt=$(cat "$receipt_path")

    local checkpoint_label
    checkpoint_label=$(cat "$STATE_FILE" | jq -r --arg id "$checkpoint_id" '.checkpoints[] | select(.checkpointId == $id) | .label // ""')

    local updated_receipt
    updated_receipt=$(echo "$receipt" | jq \
        --arg id "$checkpoint_id" \
        --arg label "$checkpoint_label" \
        '
        .execution.checkpointId = $id |
        .execution.checkpointLabel = $label
        ')

    echo "$updated_receipt" > "$receipt_path"

    echo '{"linked": true, "checkpointId": "'"$checkpoint_id"'"}'
}

# Get checkpoint info by ID
get_checkpoint() {
    local checkpoint_id="$1"

    init_state

    local checkpoint
    checkpoint=$(jq -r --arg id "$checkpoint_id" '.checkpoints[] | select(.checkpointId == $id)' "$STATE_FILE")

    if [[ -z "$checkpoint" || "$checkpoint" == "null" ]]; then
        echo '{"error": "Checkpoint not found"}'
        return 1
    fi

    echo "$checkpoint"
}

# List recent checkpoints
list_checkpoints() {
    local limit="${1:-10}"

    init_state

    jq --argjson limit "$limit" '.checkpoints | .[-$limit:]' "$STATE_FILE"
}

# Suggest revert if issues detected
suggest_revert() {
    local receipt_id="$1"
    local issue_description="$2"
    local config="${3:-{}}"

    local suggest_enabled
    suggest_enabled=$(echo "$config" | jq -r '.checkpoints.suggestRevert // true')

    if [[ "$suggest_enabled" != "true" ]]; then
        echo '{"suggested": false, "reason": "Revert suggestions disabled"}'
        return 0
    fi

    init_state

    # Find checkpoint associated with this receipt
    local checkpoint
    checkpoint=$(jq -r --arg rid "$receipt_id" '.checkpoints[] | select(.receiptId == $rid)' "$STATE_FILE")

    if [[ -z "$checkpoint" || "$checkpoint" == "null" ]]; then
        echo '{"suggested": false, "reason": "No checkpoint found for this receipt"}'
        return 0
    fi

    local checkpoint_id
    checkpoint_id=$(echo "$checkpoint" | jq -r '.checkpointId')

    local checkpoint_label
    checkpoint_label=$(echo "$checkpoint" | jq -r '.label')

    cat <<EOF
{
    "suggested": true,
    "checkpointId": "$checkpoint_id",
    "label": "$checkpoint_label",
    "issue": "$issue_description",
    "message": "An issue was detected. Would you like to revert to checkpoint '$checkpoint_label' (created before this action)?",
    "actions": [
        {"key": "1", "label": "Revert", "action": "revert", "checkpointId": "$checkpoint_id"},
        {"key": "2", "label": "Keep changes", "action": "keep"},
        {"key": "3", "label": "Show diff", "action": "diff"}
    ]
}
EOF
}

# Mark checkpoint as restored
mark_checkpoint_restored() {
    local checkpoint_id="$1"

    init_state

    local current_state
    current_state=$(cat "$STATE_FILE")

    local timestamp
    timestamp=$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")

    local updated_state
    updated_state=$(echo "$current_state" | jq \
        --arg id "$checkpoint_id" \
        --arg ts "$timestamp" \
        '
        .checkpoints = [.checkpoints[] | if .checkpointId == $id then .restored = true | .restoredAt = $ts else . end] |
        .stats.checkpointsRestored = (.stats.checkpointsRestored + 1)
        ')

    echo "$updated_state" > "$STATE_FILE"

    echo '{"restored": true, "checkpointId": "'"$checkpoint_id"'", "restoredAt": "'"$timestamp"'"}'
}

# Clean up old checkpoints from state
cleanup_checkpoints() {
    local max_checkpoints="${1:-100}"

    init_state

    local current_state
    current_state=$(cat "$STATE_FILE")

    local checkpoint_count
    checkpoint_count=$(echo "$current_state" | jq '.checkpoints | length')

    if [[ $checkpoint_count -le $max_checkpoints ]]; then
        echo '{"cleaned": 0, "remaining": '"$checkpoint_count"'}'
        return 0
    fi

    local to_remove=$((checkpoint_count - max_checkpoints))

    local updated_state
    updated_state=$(echo "$current_state" | jq --argjson keep "$max_checkpoints" '.checkpoints = .checkpoints[-$keep:]')

    echo "$updated_state" > "$STATE_FILE"

    echo '{"cleaned": '"$to_remove"', "remaining": '"$max_checkpoints"'}'
}

# Get session state
get_session_state() {
    init_state
    cat "$STATE_FILE"
}

# Update session state
update_session_state() {
    local updates="$1"

    init_state

    local current_state
    current_state=$(cat "$STATE_FILE")

    local updated_state
    updated_state=$(echo "$current_state" | jq --argjson updates "$updates" '. * $updates')

    echo "$updated_state" > "$STATE_FILE"
    echo "$updated_state"
}

# If run directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    COMMAND="${1:-help}"

    case "$COMMAND" in
        create)
            INPUT=$(cat)
            TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // .toolName // ""')
            SEVERITY=$(echo "$INPUT" | jq -r '.severity // "HIGH"')
            RECEIPT_ID=$(echo "$INPUT" | jq -r '.receipt_id // .receiptId // ""')
            CONFIG=$(echo "$INPUT" | jq -c '.config // {}')
            TASK_SUMMARY=$(echo "$INPUT" | jq -r '.task_summary // .taskSummary // ""')

            create_checkpoint "$TOOL_NAME" "$SEVERITY" "$RECEIPT_ID" "$CONFIG" "$TASK_SUMMARY"
            ;;
        link)
            CHECKPOINT_ID="$2"
            RECEIPT_PATH="$3"
            CONFIG="${4:-{}}"
            link_checkpoint_to_receipt "$CHECKPOINT_ID" "$RECEIPT_PATH" "$CONFIG"
            ;;
        get)
            CHECKPOINT_ID="$2"
            get_checkpoint "$CHECKPOINT_ID"
            ;;
        list)
            LIMIT="${2:-10}"
            list_checkpoints "$LIMIT"
            ;;
        suggest-revert)
            INPUT=$(cat)
            RECEIPT_ID=$(echo "$INPUT" | jq -r '.receipt_id // .receiptId // ""')
            ISSUE=$(echo "$INPUT" | jq -r '.issue // ""')
            CONFIG=$(echo "$INPUT" | jq -c '.config // {}')
            suggest_revert "$RECEIPT_ID" "$ISSUE" "$CONFIG"
            ;;
        restored)
            CHECKPOINT_ID="$2"
            mark_checkpoint_restored "$CHECKPOINT_ID"
            ;;
        cleanup)
            MAX="${2:-100}"
            cleanup_checkpoints "$MAX"
            ;;
        state)
            get_session_state
            ;;
        update-state)
            UPDATES=$(cat)
            update_session_state "$UPDATES"
            ;;
        help|*)
            cat <<EOF
ICR Checkpoint Manager

Usage: $0 <command> [args]

Commands:
    create          Create a checkpoint (reads JSON from stdin)
    link <id> <path> [config]  Link checkpoint to receipt file
    get <id>        Get checkpoint by ID
    list [limit]    List recent checkpoints
    suggest-revert  Suggest reverting (reads JSON from stdin)
    restored <id>   Mark checkpoint as restored
    cleanup [max]   Clean up old checkpoints
    state           Get session state
    update-state    Update session state (reads JSON from stdin)
    help            Show this help

Examples:
    echo '{"tool_name":"Bash","severity":"CRITICAL","receipt_id":"abc"}' | $0 create
    $0 list 5
    $0 get chk-123456
EOF
            ;;
    esac
fi
