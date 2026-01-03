#!/bin/bash
# ICR Decision Tree Engine
# Routes actions to appropriate verification based on severity x confidence
# Routes: AUTO_APPROVE, AUTO_APPROVE_TRUST_MODE, AI_REVIEW, HUMAN_REVIEW

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default thresholds (Conservative preset)
declare -A DEFAULT_THRESHOLDS_AUTO
declare -A DEFAULT_THRESHOLDS_AI
declare -A DEFAULT_THRESHOLDS_HUMAN

DEFAULT_THRESHOLDS_AUTO=(
    ["LOW"]="0.50"
    ["MEDIUM"]="0.70"
    ["HIGH"]="0.90"
    ["CRITICAL"]="1.01"  # Never auto-approve
)

DEFAULT_THRESHOLDS_AI=(
    ["LOW"]="0.30"
    ["MEDIUM"]="0.50"
    ["HIGH"]="0.70"
    ["CRITICAL"]="0.90"
)

DEFAULT_THRESHOLDS_HUMAN=(
    ["LOW"]="0.00"
    ["MEDIUM"]="0.30"
    ["HIGH"]="0.50"
    ["CRITICAL"]="0.00"
)

# Get threshold from config or defaults
get_threshold() {
    local config="$1"
    local severity="$2"
    local threshold_type="$3"  # autoApprove, aiReview, humanReview

    local threshold
    threshold=$(echo "$config" | jq -r ".thresholds.$severity.$threshold_type // empty")

    if [[ -z "$threshold" || "$threshold" == "null" ]]; then
        case "$threshold_type" in
            autoApprove)
                threshold="${DEFAULT_THRESHOLDS_AUTO[$severity]:-0.70}"
                ;;
            aiReview)
                threshold="${DEFAULT_THRESHOLDS_AI[$severity]:-0.50}"
                ;;
            humanReview)
                threshold="${DEFAULT_THRESHOLDS_HUMAN[$severity]:-0.30}"
                ;;
        esac
    fi

    echo "$threshold"
}

# Check if trust mode is enabled
is_trust_mode_enabled() {
    local config="$1"
    local session_state="$2"

    # Check if trust mode is allowed in config
    local trust_mode_enabled
    trust_mode_enabled=$(echo "$config" | jq -r '.bypass.sessionTrustModeEnabled // true')

    if [[ "$trust_mode_enabled" != "true" ]]; then
        echo "false"
        return
    fi

    # Check session state for active trust mode
    local session_trust
    session_trust=$(echo "$session_state" | jq -r '.trustModeEnabled // false')

    echo "$session_trust"
}

# Check if CRITICAL should be excluded from trust mode
should_exclude_critical_from_trust() {
    local config="$1"

    local exclude
    exclude=$(echo "$config" | jq -r '.bypass.trustModeExcludesCritical // true')

    echo "$exclude"
}

# Main decision function
make_decision() {
    local severity="$1"
    local confidence="$2"
    local config="${3:-{}}"
    local session_state="${4:-{}}"
    local manual_check="${5:-false}"

    # If manual check is requested, always go to human review
    if [[ "$manual_check" == "true" ]]; then
        echo '{"route": "HUMAN_REVIEW", "reason": "Manual check requested via /icr:check"}'
        return 0
    fi

    # Check for trust mode
    local trust_enabled
    trust_enabled=$(is_trust_mode_enabled "$config" "$session_state")

    if [[ "$trust_enabled" == "true" ]]; then
        # Check if CRITICAL should bypass trust mode
        local exclude_critical
        exclude_critical=$(should_exclude_critical_from_trust "$config")

        if [[ "$severity" == "CRITICAL" && "$exclude_critical" == "true" ]]; then
            # CRITICAL bypasses trust mode, continue to normal decision
            :
        else
            # Trust mode active and not excluded
            echo '{"route": "AUTO_APPROVE_TRUST_MODE", "reason": "Trust mode enabled for this session"}'
            return 0
        fi
    fi

    # Get thresholds for this severity level
    local auto_threshold
    local ai_threshold
    local human_threshold

    auto_threshold=$(get_threshold "$config" "$severity" "autoApprove")
    ai_threshold=$(get_threshold "$config" "$severity" "aiReview")
    human_threshold=$(get_threshold "$config" "$severity" "humanReview")

    # Make decision based on confidence vs thresholds
    local route=""
    local reason=""

    # Check auto-approve first (highest confidence requirement)
    if (( $(echo "$confidence >= $auto_threshold" | bc -l) )); then
        route="AUTO_APPROVE"
        reason="Confidence $confidence >= auto-approve threshold $auto_threshold for $severity severity"

    # Check AI review next
    elif (( $(echo "$confidence >= $ai_threshold" | bc -l) )); then
        route="AI_REVIEW"
        reason="Confidence $confidence >= AI review threshold $ai_threshold but < auto-approve $auto_threshold for $severity severity"

    # Default to human review
    else
        route="HUMAN_REVIEW"
        reason="Confidence $confidence < AI review threshold $ai_threshold for $severity severity"
    fi

    # Build result JSON
    cat <<EOF
{
    "route": "$route",
    "reason": "$reason",
    "severity": "$severity",
    "confidence": $confidence,
    "thresholdsUsed": {
        "autoApprove": $auto_threshold,
        "aiReview": $ai_threshold,
        "humanReview": $human_threshold
    },
    "trustModeActive": $trust_enabled
}
EOF
}

# Evaluate AI review result and determine next action
evaluate_ai_review() {
    local ai_result="$1"
    local config="${2:-{}}"

    local ai_decision
    ai_decision=$(echo "$ai_result" | jq -r '.decision // "ESCALATE"')

    local concerns
    concerns=$(echo "$ai_result" | jq -r '.concerns // []')

    local concerns_count
    concerns_count=$(echo "$concerns" | jq 'length')

    case "$ai_decision" in
        APPROVE)
            if [[ "$concerns_count" -gt 0 ]]; then
                echo '{"action": "PROCEED_WITH_CAUTION", "reason": "AI approved with concerns noted"}'
            else
                echo '{"action": "PROCEED", "reason": "AI approved without concerns"}'
            fi
            ;;
        ESCALATE)
            echo '{"action": "HUMAN_REVIEW", "reason": "AI review escalated to human"}'
            ;;
        BLOCK)
            echo '{"action": "BLOCK", "reason": "AI review blocked action"}'
            ;;
        *)
            echo '{"action": "HUMAN_REVIEW", "reason": "Unknown AI decision, escalating to human"}'
            ;;
    esac
}

# Format decision for output to hook
format_hook_response() {
    local decision="$1"
    local receipt_id="$2"
    local checkpoint_label="${3:-}"

    local route
    route=$(echo "$decision" | jq -r '.route')

    local should_proceed="false"
    local create_checkpoint="false"

    case "$route" in
        AUTO_APPROVE|AUTO_APPROVE_TRUST_MODE)
            should_proceed="true"
            ;;
        AI_REVIEW)
            # AI review will be handled separately
            should_proceed="pending_ai_review"
            ;;
        HUMAN_REVIEW)
            # Human review will be handled separately
            should_proceed="pending_human_review"
            ;;
    esac

    # Determine if checkpoint should be created
    local severity
    severity=$(echo "$decision" | jq -r '.severity // "MEDIUM"')

    case "$severity" in
        HIGH|CRITICAL)
            create_checkpoint="true"
            ;;
    esac

    cat <<EOF
{
    "shouldProceed": "$should_proceed",
    "route": "$route",
    "reason": $(echo "$decision" | jq '.reason'),
    "receiptId": "$receipt_id",
    "createCheckpoint": $create_checkpoint,
    "checkpointLabel": "$checkpoint_label"
}
EOF
}

# If run directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ $# -ge 2 ]]; then
        SEVERITY="$1"
        CONFIDENCE="$2"
        CONFIG="${3:-{}}"
        SESSION_STATE="${4:-{}}"
        MANUAL_CHECK="${5:-false}"
    else
        INPUT=$(cat)
        SEVERITY=$(echo "$INPUT" | jq -r '.severity // "MEDIUM"')
        CONFIDENCE=$(echo "$INPUT" | jq -r '.confidence // 0.5')
        CONFIG=$(echo "$INPUT" | jq -c '.config // {}')
        SESSION_STATE=$(echo "$INPUT" | jq -c '.session_state // .sessionState // {}')
        MANUAL_CHECK=$(echo "$INPUT" | jq -r '.manual_check // .manualCheck // false')
    fi

    make_decision "$SEVERITY" "$CONFIDENCE" "$CONFIG" "$SESSION_STATE" "$MANUAL_CHECK"
fi
