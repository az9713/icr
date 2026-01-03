#!/bin/bash
# ICR SubagentStop Hook
# Reviews multi-step work from subagents before completion
# Aggregates severity across all actions and presents summary for review

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"

# Source library scripts
source "${LIB_DIR}/common.sh"

# Parse subagent stop input
parse_input() {
    local input="$1"

    SUBAGENT_ID=$(echo "$input" | jq -r '.subagent_id // .subagentId // ""')
    SUBAGENT_TYPE=$(echo "$input" | jq -r '.subagent_type // .subagentType // "general-purpose"')
    ACTIONS_TAKEN=$(echo "$input" | jq -c '.actions_taken // .actionsTaken // []')
    SUMMARY=$(echo "$input" | jq -r '.summary // ""')
    SESSION_ID=$(echo "$input" | jq -r '.session_id // .sessionId // ""')

    if [[ -z "$SESSION_ID" || "$SESSION_ID" == "null" ]]; then
        SESSION_ID=$(get_session_id)
    fi
}

# Calculate aggregate severity from actions
calculate_aggregate_severity() {
    local actions="$1"

    local action_count
    action_count=$(echo "$actions" | jq 'length')

    if [[ "$action_count" == "0" ]]; then
        echo "LOW"
        return
    fi

    local max_severity_num=1
    local has_critical="false"
    local has_high="false"

    local i=0
    while [[ $i -lt $action_count ]]; do
        local action
        action=$(echo "$actions" | jq ".[$i]")

        local tool_name
        tool_name=$(echo "$action" | jq -r '.tool // ""')

        local tool_args
        tool_args=$(echo "$action" | jq -c '.args // {}')

        # Classify each action
        local classification
        classification=$(echo "{\"tool_name\": \"$tool_name\", \"tool_input\": $tool_args, \"config\": $CONFIG}" | \
            bash "${LIB_DIR}/severity.sh" 2>/dev/null || echo '{"severity": "MEDIUM"}')

        local severity
        severity=$(echo "$classification" | jq -r '.severity')

        local sev_num
        sev_num=$(severity_to_number "$severity")

        if [[ $sev_num -gt $max_severity_num ]]; then
            max_severity_num=$sev_num
        fi

        if [[ "$severity" == "CRITICAL" ]]; then
            has_critical="true"
        fi

        if [[ "$severity" == "HIGH" ]]; then
            has_high="true"
        fi

        ((i++))
    done

    # If any action was CRITICAL, aggregate is CRITICAL
    if [[ "$has_critical" == "true" ]]; then
        echo "CRITICAL"
    # If multiple HIGH actions, escalate to CRITICAL
    elif [[ "$has_high" == "true" && $action_count -gt 3 ]]; then
        echo "CRITICAL"
    else
        number_to_severity "$max_severity_num"
    fi
}

# Generate summary intent for subagent work
generate_subagent_intent() {
    local actions="$1"
    local summary="$2"
    local aggregate_severity="$3"

    local action_count
    action_count=$(echo "$actions" | jq 'length')

    # Categorize actions by tool
    local tool_breakdown
    tool_breakdown=$(echo "$actions" | jq '[.[].tool] | group_by(.) | map({tool: .[0], count: length}) | sort_by(-.count)')

    # Build task description
    local task="Subagent completed $action_count actions"
    if [[ -n "$summary" ]]; then
        task="$summary ($action_count actions)"
    fi

    # Build affected list from actions
    local affected=()
    affected+=("$action_count tool calls executed")

    local tool_list
    tool_list=$(echo "$tool_breakdown" | jq -r '.[] | "\(.tool): \(.count)"')
    while IFS= read -r line; do
        [[ -n "$line" ]] && affected+=("$line")
    done <<< "$tool_list"

    local affected_json
    affected_json=$(printf '%s\n' "${affected[@]}" | jq -R . | jq -s .)

    # Determine reversibility based on aggregate severity
    local can_undo="partial"
    local effort="moderate"
    case "$aggregate_severity" in
        LOW) can_undo="true"; effort="trivial" ;;
        MEDIUM) can_undo="partial"; effort="moderate" ;;
        HIGH) can_undo="partial"; effort="significant" ;;
        CRITICAL) can_undo="false"; effort="impossible" ;;
    esac

    # Build intent document
    cat <<EOF
{
    "task": "$task",
    "whoWhat": {
        "affected": $affected_json,
        "excluded": ["Actions outside subagent scope"]
    },
    "boundaries": [
        "Subagent operated within defined scope",
        "No unauthorized external access"
    ],
    "ifUncertain": "Review individual actions for details",
    "reversibility": {
        "canUndo": "$can_undo",
        "method": "Review and undo individual actions",
        "effort": "$effort"
    },
    "alternatives": [],
    "confidenceBreakdown": {
        "overall": 0.70,
        "components": {
            "ambiguityAnalysis": {"score": 0.70, "reason": "Subagent task interpretation"},
            "intentToActionDistance": {"score": 0.70, "reason": "Multiple actions taken"},
            "historicalPatterns": {"score": 0.70, "reason": "Aggregate pattern"},
            "uncertaintyMarkers": {"score": 0.70, "reason": "Subagent context"}
        }
    },
    "subagentContext": {
        "subagentId": "$SUBAGENT_ID",
        "subagentType": "$SUBAGENT_TYPE",
        "actionCount": $action_count,
        "toolBreakdown": $tool_breakdown
    }
}
EOF
}

# Main entry point
main() {
    require_jq

    # Read input from stdin
    local input
    input=$(read_json_input)

    # Parse input
    parse_input "$input"

    if [[ -z "$SUBAGENT_ID" ]]; then
        log_error "No subagent ID provided"
        echo '{"decision": "proceed", "reason": "No subagent context"}'
        exit 0
    fi

    log_info "ICR subagent check for: $SUBAGENT_ID ($SUBAGENT_TYPE)"

    # Load configuration
    CONFIG=$(load_config)

    # Check if ICR is enabled
    if ! is_icr_enabled "$CONFIG"; then
        echo '{"decision": "proceed", "reason": "ICR disabled"}'
        exit 0
    fi

    # Check if hook is enabled
    local hook_enabled
    hook_enabled=$(echo "$CONFIG" | jq -r '.hooks.subagentStop.enabled // true')

    if [[ "$hook_enabled" != "true" ]]; then
        echo '{"decision": "proceed", "reason": "Hook disabled"}'
        exit 0
    fi

    # Calculate aggregate severity
    local aggregate_severity
    aggregate_severity=$(calculate_aggregate_severity "$ACTIONS_TAKEN")
    log_info "Aggregate severity: $aggregate_severity"

    # Generate subagent intent
    local intent_doc
    intent_doc=$(generate_subagent_intent "$ACTIONS_TAKEN" "$SUMMARY" "$aggregate_severity")

    # Determine if human review is needed
    local needs_review="false"
    case "$aggregate_severity" in
        HIGH|CRITICAL)
            needs_review="true"
            ;;
    esac

    # Check session trust mode
    if [[ -f "$ICR_STATE_FILE" ]]; then
        local trust_enabled
        trust_enabled=$(jq -r '.trustModeEnabled // false' "$ICR_STATE_FILE")

        if [[ "$trust_enabled" == "true" && "$aggregate_severity" != "CRITICAL" ]]; then
            needs_review="false"
        fi
    fi

    # Create receipt for subagent completion
    local receipt_result
    receipt_result=$(cat <<EOF | bash "${LIB_DIR}/receipt.sh" create
{
    "session_id": "$SESSION_ID",
    "tool_name": "Task",
    "tool_input": {"subagentId": "$SUBAGENT_ID", "type": "$SUBAGENT_TYPE"},
    "classification": {"severity": "$aggregate_severity", "classifiedBy": "aggregate", "reason": "Aggregated from subagent actions"},
    "intent": $intent_doc,
    "decision": {"route": "$(if [[ "$needs_review" == "true" ]]; then echo "HUMAN_REVIEW"; else echo "AUTO_APPROVE"; fi)", "reason": "Subagent completion check"},
    "config": $CONFIG
}
EOF
)

    local receipt_id
    receipt_id=$(echo "$receipt_result" | jq -r '.receiptId')

    # Build response
    if [[ "$needs_review" == "true" ]]; then
        local action_count
        action_count=$(echo "$ACTIONS_TAKEN" | jq 'length')

        cat <<EOF
{
    "decision": "pending",
    "route": "HUMAN_REVIEW",
    "receipt_id": "$receipt_id",
    "severity": "$aggregate_severity",
    "intent": $intent_doc,
    "message": "Subagent '$SUBAGENT_ID' completed $action_count actions. Aggregate severity: $aggregate_severity. Review before proceeding?",
    "options": [
        {"key": "1", "label": "Accept", "action": "proceed"},
        {"key": "2", "label": "Review Actions", "action": "review"},
        {"key": "3", "label": "Abort", "action": "abort"}
    ]
}
EOF
    else
        cat <<EOF
{
    "decision": "proceed",
    "reason": "Subagent completed with acceptable severity",
    "receipt_id": "$receipt_id",
    "severity": "$aggregate_severity",
    "intent": $intent_doc
}
EOF
    fi
}

# Run main if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
