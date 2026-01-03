#!/bin/bash
# ICR Receipt Logger
# Creates and stores comprehensive audit records for every intent check
# Handles file rotation, index maintenance, and retention policies

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default values
DEFAULT_RECEIPTS_DIR=".claude/icr/receipts"
DEFAULT_RETENTION_DAYS=90
DEFAULT_MAX_PER_SESSION=10000
ICR_VERSION="1.0.0"

# Generate UUID v4
generate_uuid() {
    if command -v uuidgen &>/dev/null; then
        uuidgen | tr '[:upper:]' '[:lower:]'
    else
        # Fallback: generate pseudo-UUID
        local n b
        for n in {0..15}; do
            b=$(od -An -N1 -i /dev/urandom 2>/dev/null | tr -d ' ' || echo $RANDOM)
            case $n in
                6) printf '4%x' $((b & 15)) ;;
                8) printf '%x%x' $(((b & 3) | 8)) $((b >> 4 & 15)) ;;
                3|5|7|9) printf '%02x-' $((b % 256)) ;;
                *) printf '%02x' $((b % 256)) ;;
            esac
        done
        echo
    fi
}

# Get current timestamp
get_timestamp() {
    date -u +"%Y-%m-%dT%H:%M:%S.000Z"
}

# Get timestamp in milliseconds
get_timestamp_ms() {
    date +%s%3N 2>/dev/null || echo "$(date +%s)000"
}

# Get date string for directory
get_date_string() {
    date +"%Y-%m-%d"
}

# Initialize receipts directory structure
init_receipts_dir() {
    local base_dir="${1:-$DEFAULT_RECEIPTS_DIR}"
    local session_id="$2"
    local date_str
    date_str=$(get_date_string)

    local session_dir="$base_dir/$date_str/session-$session_id"

    # Create directories
    mkdir -p "$session_dir"

    # Initialize index if doesn't exist
    local index_file="$base_dir/index.json"
    if [[ ! -f "$index_file" ]]; then
        cat > "$index_file" <<EOF
{
    "version": "$ICR_VERSION",
    "lastUpdated": "$(get_timestamp)",
    "sessions": {},
    "recentReceipts": [],
    "totalReceipts": 0,
    "oldestReceipt": null
}
EOF
    fi

    # Initialize session metadata if doesn't exist
    local session_meta="$session_dir/session-meta.json"
    if [[ ! -f "$session_meta" ]]; then
        cat > "$session_meta" <<EOF
{
    "sessionId": "$session_id",
    "started": "$(get_timestamp)",
    "lastActivity": "$(get_timestamp)",
    "status": "active",
    "receiptCount": 0,
    "currentSequence": 0,
    "stats": {
        "autoApproved": 0,
        "autoApprovedTrustMode": 0,
        "aiReviewed": 0,
        "aiApproved": 0,
        "aiEscalated": 0,
        "humanReviewed": 0,
        "humanApproved": 0,
        "humanAborted": 0,
        "bypassed": 0,
        "blocked": 0
    },
    "severityBreakdown": {
        "LOW": 0,
        "MEDIUM": 0,
        "HIGH": 0,
        "CRITICAL": 0
    },
    "confidenceStats": {
        "min": null,
        "max": null,
        "sum": 0,
        "count": 0
    },
    "trustModeHistory": [],
    "errors": []
}
EOF
    fi

    echo "$session_dir"
}

# Get next sequence number for session
get_next_sequence() {
    local session_dir="$1"
    local session_meta="$session_dir/session-meta.json"

    if [[ -f "$session_meta" ]]; then
        local current
        current=$(jq -r '.currentSequence // 0' "$session_meta")
        echo $((current + 1))
    else
        echo "1"
    fi
}

# Update session metadata after receipt
update_session_meta() {
    local session_dir="$1"
    local receipt="$2"
    local session_meta="$session_dir/session-meta.json"

    if [[ ! -f "$session_meta" ]]; then
        return 1
    fi

    local route
    route=$(echo "$receipt" | jq -r '.decision.route')

    local severity
    severity=$(echo "$receipt" | jq -r '.classification.severity')

    local confidence
    confidence=$(echo "$receipt" | jq -r '.intent.confidenceBreakdown.overall // 0.5')

    local bypassed
    bypassed=$(echo "$receipt" | jq -r '.decision.bypassed // false')

    local sequence
    sequence=$(echo "$receipt" | jq -r '.sequence')

    # Update stats based on route
    local stat_field=""
    case "$route" in
        AUTO_APPROVE) stat_field="autoApproved" ;;
        AUTO_APPROVE_TRUST_MODE) stat_field="autoApprovedTrustMode" ;;
        AI_REVIEW)
            local ai_result
            ai_result=$(echo "$receipt" | jq -r '.decision.aiReviewResult.decision // "ESCALATE"')
            case "$ai_result" in
                APPROVE) stat_field="aiApproved" ;;
                ESCALATE) stat_field="aiEscalated" ;;
                BLOCK) stat_field="blocked" ;;
            esac
            ;;
        HUMAN_REVIEW)
            local human_response
            human_response=$(echo "$receipt" | jq -r '.decision.humanResponse // "ABORT"')
            case "$human_response" in
                PROCEED) stat_field="humanApproved" ;;
                ABORT) stat_field="humanAborted" ;;
            esac
            ;;
    esac

    # Check for bypass
    if [[ "$bypassed" == "true" ]]; then
        stat_field="bypassed"
    fi

    # Read current meta
    local current_meta
    current_meta=$(cat "$session_meta")

    # Update using jq
    local updated_meta
    updated_meta=$(echo "$current_meta" | jq \
        --arg ts "$(get_timestamp)" \
        --arg severity "$severity" \
        --arg stat_field "$stat_field" \
        --argjson seq "$sequence" \
        --argjson conf "$confidence" \
        '
        .lastActivity = $ts |
        .receiptCount = (.receiptCount + 1) |
        .currentSequence = $seq |
        .severityBreakdown[$severity] = (.severityBreakdown[$severity] + 1) |
        .confidenceStats.sum = (.confidenceStats.sum + $conf) |
        .confidenceStats.count = (.confidenceStats.count + 1) |
        .confidenceStats.min = (if .confidenceStats.min == null or $conf < .confidenceStats.min then $conf else .confidenceStats.min end) |
        .confidenceStats.max = (if .confidenceStats.max == null or $conf > .confidenceStats.max then $conf else .confidenceStats.max end) |
        (if $stat_field != "" then .stats[$stat_field] = (.stats[$stat_field] + 1) else . end)
        ')

    echo "$updated_meta" > "$session_meta"
}

# Update global index
update_index() {
    local base_dir="$1"
    local session_id="$2"
    local receipt="$3"
    local session_path="$4"

    local index_file="$base_dir/index.json"

    if [[ ! -f "$index_file" ]]; then
        return 1
    fi

    local receipt_id
    receipt_id=$(echo "$receipt" | jq -r '.id')

    local sequence
    sequence=$(echo "$receipt" | jq -r '.sequence')

    local tool
    tool=$(echo "$receipt" | jq -r '.tool.name')

    local severity
    severity=$(echo "$receipt" | jq -r '.classification.severity')

    local decision
    decision=$(echo "$receipt" | jq -r '.decision.route')

    local proceeded
    proceeded=$(echo "$receipt" | jq -r '.execution.proceeded')

    local timestamp
    timestamp=$(echo "$receipt" | jq -r '.timing.created')

    # Build recent receipt entry
    local recent_entry
    recent_entry=$(cat <<EOF
{
    "id": "$receipt_id",
    "sessionId": "$session_id",
    "sequence": $sequence,
    "tool": "$tool",
    "severity": "$severity",
    "decision": "$decision",
    "outcome": $(if [[ "$proceeded" == "true" ]]; then echo '"proceeded"'; else echo '"blocked"'; fi),
    "timestamp": "$timestamp"
}
EOF
)

    # Update index
    local current_index
    current_index=$(cat "$index_file")

    local updated_index
    updated_index=$(echo "$current_index" | jq \
        --arg ts "$(get_timestamp)" \
        --arg sid "$session_id" \
        --arg path "$session_path" \
        --argjson recent "$recent_entry" \
        '
        .lastUpdated = $ts |
        .totalReceipts = (.totalReceipts + 1) |
        .sessions[$sid] = {
            "started": (.sessions[$sid].started // $ts),
            "lastActivity": $ts,
            "receiptCount": ((.sessions[$sid].receiptCount // 0) + 1),
            "path": $path,
            "status": "active"
        } |
        .recentReceipts = ([$recent] + .recentReceipts | .[0:50])
        ')

    echo "$updated_index" > "$index_file"
}

# Create receipt
create_receipt() {
    local session_id="$1"
    local tool_name="$2"
    local tool_input="$3"
    local classification="$4"
    local intent_doc="$5"
    local decision="$6"
    local config="${7:-{}}"

    local base_dir
    base_dir=$(echo "$config" | jq -r '.receipts.directory // "'$DEFAULT_RECEIPTS_DIR'"')

    # Initialize directories
    local session_dir
    session_dir=$(init_receipts_dir "$base_dir" "$session_id")

    # Generate receipt ID and sequence
    local receipt_id
    receipt_id=$(generate_uuid)

    local sequence
    sequence=$(get_next_sequence "$session_dir")

    local timestamp
    timestamp=$(get_timestamp)

    local timestamp_ms
    timestamp_ms=$(get_timestamp_ms)

    # Sanitize tool name for filename
    local tool_safe
    tool_safe=$(echo "$tool_name" | tr -cd '[:alnum:]_-')

    # Build filename
    local seq_padded
    seq_padded=$(printf "%03d" "$sequence")
    local filename="${seq_padded}-${timestamp_ms}-${tool_safe}.json"
    local receipt_path="$session_dir/$filename"

    # Extract route and severity
    local route
    route=$(echo "$decision" | jq -r '.route')

    local severity
    severity=$(echo "$classification" | jq -r '.severity')

    local confidence
    confidence=$(echo "$intent_doc" | jq -r '.confidenceBreakdown.overall // 0.5')

    # Build receipt
    local receipt
    receipt=$(cat <<EOF
{
    "id": "$receipt_id",
    "sequence": $sequence,
    "timing": {
        "created": "$timestamp",
        "checkStarted": "$timestamp",
        "intentGenerated": "$timestamp",
        "confidenceCalculated": "$timestamp",
        "decisionMade": "$timestamp",
        "userPromptShown": null,
        "userResponded": null,
        "checkCompleted": null,
        "executionStarted": null,
        "executionCompleted": null,
        "receiptWritten": null,
        "durations": {
            "intentGenerationMs": 0,
            "confidenceCalculationMs": 0,
            "decisionMs": 0,
            "userResponseMs": null,
            "executionMs": null,
            "totalCheckMs": 0
        }
    },
    "session": {
        "sessionId": "$session_id",
        "conversationTurn": 1,
        "parentReceiptId": null,
        "trustModeEnabled": $(echo "$decision" | jq '.trustModeActive // false'),
        "trustModeEnabledAt": null
    },
    "tool": {
        "name": "$tool_name",
        "argsHash": "sha256:$(echo "$tool_input" | sha256sum 2>/dev/null | cut -d' ' -f1 || echo 'unknown')",
        "argsPreview": $(echo "$tool_input" | jq -c '.' | head -c 200 | jq -Rs .),
        "argsFull": $tool_input,
        "affectedFiles": $(echo "$intent_doc" | jq '.whoWhat.affected // []'),
        "affectedFilesCount": null,
        "affectedFilesSize": null,
        "externalEndpoints": [],
        "mcpServer": null
    },
    "classification": $classification,
    "intent": $intent_doc,
    "decision": {
        "route": "$route",
        "reason": $(echo "$decision" | jq '.reason'),
        "thresholdsUsed": $(echo "$decision" | jq '.thresholdsUsed // {}'),
        "aiReviewResult": null,
        "humanResponse": null,
        "humanResponseTime": null,
        "bypassed": false,
        "editedIntent": null
    },
    "execution": {
        "proceeded": false,
        "outcome": null,
        "error": null,
        "checkpointId": null,
        "checkpointLabel": null
    },
    "feedback": {
        "mode": $(echo "$config" | jq '.feedback.mode // "minimal"'),
        "sentToClaude": null
    },
    "metadata": {
        "icrVersion": "$ICR_VERSION",
        "configVersion": $(echo "$config" | jq '.version // "1.0.0"'),
        "claudeCodeVersion": null
    }
}
EOF
)

    # Write receipt atomically (write to temp then move)
    local temp_file="${receipt_path}.tmp"
    echo "$receipt" | jq '.' > "$temp_file"
    mv "$temp_file" "$receipt_path"

    # Update session metadata
    update_session_meta "$session_dir" "$receipt"

    # Update global index
    local date_str
    date_str=$(get_date_string)
    update_index "$base_dir" "$session_id" "$receipt" "$date_str/session-$session_id"

    # Return receipt info
    cat <<EOF
{
    "receiptId": "$receipt_id",
    "sequence": $sequence,
    "path": "$receipt_path",
    "receipt": $receipt
}
EOF
}

# Update receipt after completion
update_receipt() {
    local receipt_path="$1"
    local updates="$2"

    if [[ ! -f "$receipt_path" ]]; then
        echo '{"error": "Receipt not found"}'
        return 1
    fi

    local current_receipt
    current_receipt=$(cat "$receipt_path")

    # Merge updates
    local updated_receipt
    updated_receipt=$(echo "$current_receipt" | jq --argjson updates "$updates" '. * $updates')

    # Update timing
    updated_receipt=$(echo "$updated_receipt" | jq --arg ts "$(get_timestamp)" '.timing.receiptWritten = $ts')

    # Write atomically
    local temp_file="${receipt_path}.tmp"
    echo "$updated_receipt" | jq '.' > "$temp_file"
    mv "$temp_file" "$receipt_path"

    echo "$updated_receipt"
}

# Clean up old receipts based on retention policy
cleanup_old_receipts() {
    local base_dir="${1:-$DEFAULT_RECEIPTS_DIR}"
    local retention_days="${2:-$DEFAULT_RETENTION_DAYS}"

    if [[ ! -d "$base_dir" ]]; then
        return 0
    fi

    local cutoff_date
    cutoff_date=$(date -d "$retention_days days ago" +%Y-%m-%d 2>/dev/null || \
                  date -v-${retention_days}d +%Y-%m-%d 2>/dev/null || \
                  echo "")

    if [[ -z "$cutoff_date" ]]; then
        return 0
    fi

    local deleted_count=0

    for date_dir in "$base_dir"/*/; do
        [[ ! -d "$date_dir" ]] && continue

        local dir_name
        dir_name=$(basename "$date_dir")

        # Check if directory name is a date
        if [[ "$dir_name" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
            if [[ "$dir_name" < "$cutoff_date" ]]; then
                rm -rf "$date_dir"
                ((deleted_count++))
            fi
        fi
    done

    echo "{\"deletedDirectories\": $deleted_count, \"cutoffDate\": \"$cutoff_date\"}"
}

# If run directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    COMMAND="${1:-create}"

    case "$COMMAND" in
        create)
            INPUT=$(cat)
            SESSION_ID=$(echo "$INPUT" | jq -r '.session_id // .sessionId // "default"')
            TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // .toolName // ""')
            TOOL_INPUT=$(echo "$INPUT" | jq -c '.tool_input // .toolInput // {}')
            CLASSIFICATION=$(echo "$INPUT" | jq -c '.classification // {}')
            INTENT_DOC=$(echo "$INPUT" | jq -c '.intent // .intentDoc // {}')
            DECISION=$(echo "$INPUT" | jq -c '.decision // {}')
            CONFIG=$(echo "$INPUT" | jq -c '.config // {}')

            create_receipt "$SESSION_ID" "$TOOL_NAME" "$TOOL_INPUT" "$CLASSIFICATION" "$INTENT_DOC" "$DECISION" "$CONFIG"
            ;;
        update)
            RECEIPT_PATH="$2"
            UPDATES=$(cat)
            update_receipt "$RECEIPT_PATH" "$UPDATES"
            ;;
        cleanup)
            BASE_DIR="${2:-$DEFAULT_RECEIPTS_DIR}"
            RETENTION="${3:-$DEFAULT_RETENTION_DAYS}"
            cleanup_old_receipts "$BASE_DIR" "$RETENTION"
            ;;
        *)
            echo "Usage: $0 {create|update <path>|cleanup [dir] [days]}"
            exit 1
            ;;
    esac
fi
