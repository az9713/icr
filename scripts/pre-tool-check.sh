#!/bin/bash
# ICR PreToolUse Hook
# Main entry point for intent checking before tool execution
#
# Flow:
# 1. Check if tool is excluded
# 2. Load configuration
# 3. Classify severity
# 4. Generate intent document
# 5. Calculate confidence
# 6. Evaluate decision tree
# 7. Execute appropriate route (auto/AI/human review)
# 8. Log receipt

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"

# Source library scripts
source "${LIB_DIR}/common.sh"

# Parse input from Claude Code
parse_input() {
    local input="$1"

    TOOL_NAME=$(echo "$input" | jq -r '.tool_name // .toolName // ""')
    TOOL_INPUT=$(echo "$input" | jq -c '.tool_input // .toolInput // {}')
    SESSION_ID=$(echo "$input" | jq -r '.session_id // .sessionId // ""')
    CONVERSATION_TURN=$(echo "$input" | jq -r '.conversation_turn // .conversationTurn // 1')
    USER_PROMPT=$(echo "$input" | jq -r '.user_prompt // .userPrompt // ""')
    CONVERSATION_CONTEXT=$(echo "$input" | jq -r '.conversation_context // .conversationContext // ""')

    # Get or generate session ID
    if [[ -z "$SESSION_ID" || "$SESSION_ID" == "null" ]]; then
        SESSION_ID=$(get_session_id)
    fi
}

# Check if tool is in exclude list
is_tool_excluded() {
    local tool_name="$1"
    local config="$2"

    # Check include list first (if non-empty, only these tools are checked)
    local include_tools
    include_tools=$(echo "$config" | jq -r '.hooks.preToolUse.includeTools // []')
    local include_count
    include_count=$(echo "$include_tools" | jq 'length')

    if [[ "$include_count" -gt 0 ]]; then
        local is_included
        is_included=$(echo "$include_tools" | jq --arg t "$tool_name" 'any(. == $t)')
        if [[ "$is_included" == "false" ]]; then
            log_debug "Tool $tool_name not in include list"
            return 0  # Excluded (not in include list)
        fi
        return 1  # Included
    fi

    # Check exclude list
    local exclude_tools
    exclude_tools=$(echo "$config" | jq -r '.hooks.preToolUse.excludeTools // ["Read", "Glob", "Grep", "Ls"]')

    local is_excluded
    is_excluded=$(echo "$exclude_tools" | jq --arg t "$tool_name" 'any(. == $t)')

    if [[ "$is_excluded" == "true" ]]; then
        log_debug "Tool $tool_name is in exclude list"
        return 0  # Excluded
    fi

    return 1  # Not excluded
}

# Run the ICR check pipeline
run_icr_check() {
    local start_time
    start_time=$(timestamp_ms)

    # Step 1: Classify severity
    log_info "Classifying severity for $TOOL_NAME"
    local classification
    classification=$(echo "{\"tool_name\": \"$TOOL_NAME\", \"tool_input\": $TOOL_INPUT, \"config\": $CONFIG}" | \
        bash "${LIB_DIR}/severity.sh")

    local severity
    severity=$(echo "$classification" | jq -r '.severity')
    log_info "Severity: $severity"

    # Step 2: Calculate confidence
    log_info "Calculating confidence"
    local confidence_result
    confidence_result=$(bash "${LIB_DIR}/confidence.sh" "$USER_PROMPT" "$TOOL_NAME" "$TOOL_INPUT" "$CONFIG" "$ICR_RECEIPTS_DIR")

    local confidence
    confidence=$(echo "$confidence_result" | jq -r '.overall')
    log_info "Confidence: $confidence"

    # Step 3: Generate intent document
    log_info "Generating intent document"
    local intent_doc
    intent_doc=$(bash "${LIB_DIR}/intent.sh" "$USER_PROMPT" "$TOOL_NAME" "$TOOL_INPUT" "$confidence_result")

    # Merge confidence breakdown into intent doc
    intent_doc=$(echo "$intent_doc" | jq --argjson conf "$confidence_result" '.confidenceBreakdown = $conf')

    # Step 4: Check session state for manual check flag
    local manual_check="false"
    if [[ -f "$ICR_STATE_FILE" ]]; then
        manual_check=$(jq -r '.manualCheckNext // false' "$ICR_STATE_FILE")

        # Clear the flag if it was set
        if [[ "$manual_check" == "true" ]]; then
            jq '.manualCheckNext = false' "$ICR_STATE_FILE" > "${ICR_STATE_FILE}.tmp"
            mv "${ICR_STATE_FILE}.tmp" "$ICR_STATE_FILE"
        fi
    fi

    local session_state
    if [[ -f "$ICR_STATE_FILE" ]]; then
        session_state=$(cat "$ICR_STATE_FILE")
    else
        session_state='{}'
    fi

    # Step 5: Evaluate decision tree
    log_info "Evaluating decision tree"
    local decision
    decision=$(bash "${LIB_DIR}/decision.sh" "$severity" "$confidence" "$CONFIG" "$session_state" "$manual_check")

    local route
    route=$(echo "$decision" | jq -r '.route')
    log_info "Route: $route"

    # Step 6: Create receipt
    log_info "Creating receipt"
    local receipt_result
    receipt_result=$(cat <<EOF | bash "${LIB_DIR}/receipt.sh" create
{
    "session_id": "$SESSION_ID",
    "tool_name": "$TOOL_NAME",
    "tool_input": $TOOL_INPUT,
    "classification": $classification,
    "intent": $intent_doc,
    "decision": $decision,
    "config": $CONFIG
}
EOF
)

    local receipt_id
    receipt_id=$(echo "$receipt_result" | jq -r '.receiptId')

    local receipt_path
    receipt_path=$(echo "$receipt_result" | jq -r '.path')

    # Step 7: Handle route
    local final_decision
    case "$route" in
        AUTO_APPROVE|AUTO_APPROVE_TRUST_MODE)
            log_info "Auto-approving action"
            final_decision="proceed"

            # Check if checkpoint needed
            if [[ "$severity" == "HIGH" || "$severity" == "CRITICAL" ]]; then
                local checkpoint_result
                checkpoint_result=$(cat <<EOF | bash "${LIB_DIR}/checkpoint.sh" create
{
    "tool_name": "$TOOL_NAME",
    "severity": "$severity",
    "receipt_id": "$receipt_id",
    "config": $CONFIG,
    "task_summary": "$(echo "$intent_doc" | jq -r '.task' | head -c 50)"
}
EOF
)
                local checkpoint_id
                checkpoint_id=$(echo "$checkpoint_result" | jq -r '.checkpointId // null')

                if [[ "$checkpoint_id" != "null" ]]; then
                    # Link checkpoint to receipt
                    bash "${LIB_DIR}/checkpoint.sh" link "$checkpoint_id" "$receipt_path" "$CONFIG"
                fi
            fi
            ;;

        AI_REVIEW)
            log_info "Triggering AI review"
            # For AI review, we'll escalate to human for now
            # Full AI review implementation would require Claude API integration
            final_decision="pending_human_review"
            ;;

        HUMAN_REVIEW)
            log_info "Triggering human review"
            final_decision="pending_human_review"
            ;;
    esac

    # Calculate timing
    local end_time
    end_time=$(timestamp_ms)
    local total_time=$((end_time - start_time))

    # Build response
    local response
    if [[ "$final_decision" == "proceed" ]]; then
        response=$(cat <<EOF
{
    "decision": "proceed",
    "reason": $(echo "$decision" | jq '.reason'),
    "receipt_id": "$receipt_id",
    "severity": "$severity",
    "confidence": $confidence,
    "route": "$route",
    "timing_ms": $total_time
}
EOF
)
    else
        # For human review, output the intent display
        local intent_display
        intent_display=$(bash "${LIB_DIR}/intent.sh" format "$intent_doc" "$severity" "$confidence" 2>/dev/null || echo "")

        response=$(cat <<EOF
{
    "decision": "pending",
    "route": "$route",
    "receipt_id": "$receipt_id",
    "receipt_path": "$receipt_path",
    "severity": "$severity",
    "confidence": $confidence,
    "intent": $intent_doc,
    "display": $(echo "$intent_display" | jq -Rs .),
    "timing_ms": $total_time,
    "options": [
        {"key": "1", "label": "Proceed", "action": "proceed"},
        {"key": "2", "label": "Edit", "action": "edit"},
        {"key": "3", "label": "Abort", "action": "abort"},
        {"key": "4", "label": "Explain", "action": "explain"},
        {"key": "5", "label": "Bypass", "action": "bypass"}
    ]
}
EOF
)
    fi

    echo "$response"
}

# Main entry point
main() {
    require_jq

    # Read input from stdin
    local input
    input=$(read_json_input)

    # Parse input
    parse_input "$input"

    if [[ -z "$TOOL_NAME" ]]; then
        log_error "No tool name provided"
        json_output "error" "No tool name provided"
        exit 1
    fi

    log_info "ICR check for tool: $TOOL_NAME"

    # Load configuration
    CONFIG=$(load_config)

    # Check if ICR is enabled
    if ! is_icr_enabled "$CONFIG"; then
        log_debug "ICR is disabled"
        echo '{"decision": "proceed", "reason": "ICR disabled"}'
        exit 0
    fi

    # Check if hook is enabled
    local hook_enabled
    hook_enabled=$(echo "$CONFIG" | jq -r '.hooks.preToolUse.enabled // true')

    if [[ "$hook_enabled" != "true" ]]; then
        log_debug "PreToolUse hook is disabled"
        echo '{"decision": "proceed", "reason": "Hook disabled"}'
        exit 0
    fi

    # Check if tool is excluded
    if is_tool_excluded "$TOOL_NAME" "$CONFIG"; then
        log_debug "Tool $TOOL_NAME is excluded from checks"
        echo '{"decision": "proceed", "reason": "Tool excluded from checks"}'
        exit 0
    fi

    # Run the ICR check
    run_icr_check
}

# Run main if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
