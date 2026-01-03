#!/bin/bash
# ICR Severity Classifier
# Classifies tool calls into severity levels: LOW, MEDIUM, HIGH, CRITICAL
# Uses 3-layer approach: static rules -> metadata inference -> user rules

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh" 2>/dev/null || true

# Severity levels
declare -A SEVERITY_ORDER=(
    ["LOW"]=1
    ["MEDIUM"]=2
    ["HIGH"]=3
    ["CRITICAL"]=4
)

# Default static rules (used if config not available)
declare -A DEFAULT_STATIC_RULES=(
    ["Read"]="LOW"
    ["Glob"]="LOW"
    ["Grep"]="LOW"
    ["Ls"]="LOW"
    ["Write"]="MEDIUM"
    ["Edit"]="MEDIUM"
    ["Bash"]="HIGH"
    ["Delete"]="CRITICAL"
    ["NotebookEdit"]="MEDIUM"
    ["TodoWrite"]="LOW"
    ["WebFetch"]="LOW"
    ["WebSearch"]="LOW"
    ["Task"]="MEDIUM"
    ["AskUserQuestion"]="LOW"
    ["KillShell"]="HIGH"
)

# Classify severity based on static rules
classify_static() {
    local tool_name="$1"
    local config="$2"

    # Try to get from config first
    local severity
    severity=$(echo "$config" | jq -r --arg tool "$tool_name" '.severity.staticRules[$tool] // empty')

    if [[ -n "$severity" && "$severity" != "null" ]]; then
        echo "$severity"
        return 0
    fi

    # Fall back to defaults
    if [[ -n "${DEFAULT_STATIC_RULES[$tool_name]:-}" ]]; then
        echo "${DEFAULT_STATIC_RULES[$tool_name]}"
        return 0
    fi

    # Unknown tool - return empty for metadata inference
    echo ""
    return 1
}

# Infer severity from tool metadata
infer_from_metadata() {
    local tool_name="$1"
    local tool_args="$2"

    local reversibility=0
    local scope=0
    local external_reach=0
    local data_sensitivity=0

    # Analyze tool name patterns
    case "$tool_name" in
        *[Dd]elete*|*[Rr]emove*|*[Dd]rop*)
            reversibility=4
            ;;
        *[Ww]rite*|*[Cc]reate*|*[Aa]dd*)
            reversibility=1
            ;;
        *[Ee]dit*|*[Mm]odify*|*[Uu]pdate*)
            reversibility=2
            ;;
        *[Rr]ead*|*[Gg]et*|*[Ll]ist*|*[Ss]earch*)
            reversibility=0
            ;;
    esac

    # Check for external reach patterns in args
    if echo "$tool_args" | grep -qiE '(http|https|ftp|ssh|api|endpoint)'; then
        external_reach=3
    fi

    # Check for sensitive data patterns
    if echo "$tool_args" | grep -qiE '(password|secret|token|key|credential|\.env)'; then
        data_sensitivity=4
    fi

    # Check for wide scope patterns
    if echo "$tool_args" | grep -qE '(\*\*|/\*|-rf|--recursive)'; then
        scope=3
    fi

    # Calculate severity based on dimensions
    local max_dimension=$reversibility
    [[ $scope -gt $max_dimension ]] && max_dimension=$scope
    [[ $external_reach -gt $max_dimension ]] && max_dimension=$external_reach
    [[ $data_sensitivity -gt $max_dimension ]] && max_dimension=$data_sensitivity

    local severity="MEDIUM"
    case $max_dimension in
        0) severity="LOW" ;;
        1) severity="LOW" ;;
        2) severity="MEDIUM" ;;
        3) severity="HIGH" ;;
        4) severity="CRITICAL" ;;
    esac

    echo "$severity"

    # Return dimensions as JSON to stderr for logging
    cat >&2 <<EOF
{
    "reversibility": $reversibility,
    "scope": $scope,
    "externalReach": $external_reach,
    "dataSensitivity": $data_sensitivity
}
EOF
}

# Apply user rules (highest priority)
apply_user_rules() {
    local tool_name="$1"
    local tool_args="$2"
    local config="$3"

    local rules_count
    rules_count=$(echo "$config" | jq '.severity.userRules | length')

    if [[ "$rules_count" == "0" || "$rules_count" == "null" ]]; then
        return 1
    fi

    local i=0
    while [[ $i -lt $rules_count ]]; do
        local rule
        rule=$(echo "$config" | jq ".severity.userRules[$i]")

        local pattern
        pattern=$(echo "$rule" | jq -r '.pattern')

        # Check if pattern matches tool name
        if echo "$tool_name" | grep -qE "$pattern"; then
            local condition
            condition=$(echo "$rule" | jq -r '.condition // empty')

            # If there's a condition, evaluate it
            if [[ -n "$condition" && "$condition" != "null" ]]; then
                # Simple condition evaluation (check if args contain pattern)
                # Note: Full JS evaluation would require node.js
                local args_condition
                args_condition=$(echo "$condition" | sed 's/args\./tool_args contains /g')

                # For now, just check if the condition pattern exists in args
                if echo "$tool_args" | grep -qE "$(echo "$condition" | grep -oE '[^(]*$' | tr -d ")'\"")"; then
                    local severity
                    severity=$(echo "$rule" | jq -r '.severity')
                    local reason
                    reason=$(echo "$rule" | jq -r '.reason // "User rule matched"')

                    echo "{\"severity\": \"$severity\", \"classifiedBy\": \"userRule\", \"reason\": \"$reason\", \"ruleIndex\": $i}"
                    return 0
                fi
            else
                # No condition, just match on pattern
                local severity
                severity=$(echo "$rule" | jq -r '.severity')
                local reason
                reason=$(echo "$rule" | jq -r '.reason // "User rule pattern matched"')

                echo "{\"severity\": \"$severity\", \"classifiedBy\": \"userRule\", \"reason\": \"$reason\", \"ruleIndex\": $i}"
                return 0
            fi
        fi

        ((i++))
    done

    return 1
}

# Main classification function
classify_severity() {
    local tool_name="$1"
    local tool_args="${2:-{}}"
    local config="${3:-{}}"

    local mode
    mode=$(echo "$config" | jq -r '.severity.mode // "hybrid"')

    local severity=""
    local classified_by=""
    local reason=""
    local dimensions="{}"

    # Layer 3: User rules (highest priority)
    local user_result
    if user_result=$(apply_user_rules "$tool_name" "$tool_args" "$config" 2>/dev/null); then
        echo "$user_result"
        return 0
    fi

    # Layer 1: Static rules
    if [[ "$mode" == "static" || "$mode" == "hybrid" ]]; then
        if severity=$(classify_static "$tool_name" "$config" 2>/dev/null) && [[ -n "$severity" ]]; then
            classified_by="staticRule"
            reason="Matched static rule for $tool_name"
        fi
    fi

    # Layer 2: Metadata inference (for hybrid mode or if static didn't match)
    if [[ -z "$severity" && ("$mode" == "inferred" || "$mode" == "hybrid") ]]; then
        local infer_enabled
        infer_enabled=$(echo "$config" | jq -r '.severity.toolMetadataInference // true')

        if [[ "$infer_enabled" == "true" ]]; then
            # Capture dimensions from stderr
            local inferred_severity
            dimensions=$(infer_from_metadata "$tool_name" "$tool_args" 2>&1 >/dev/null || echo "{}")
            inferred_severity=$(infer_from_metadata "$tool_name" "$tool_args" 2>/dev/null)

            if [[ -n "$inferred_severity" ]]; then
                severity="$inferred_severity"
                classified_by="metadata"
                reason="Inferred from tool metadata and arguments"
            fi
        fi
    fi

    # Default fallback
    if [[ -z "$severity" ]]; then
        severity="MEDIUM"
        classified_by="default"
        reason="No matching rule found, using default"
    fi

    # Output result as JSON
    cat <<EOF
{
    "severity": "$severity",
    "classifiedBy": "$classified_by",
    "reason": "$reason",
    "ruleIndex": null,
    "dimensions": $dimensions
}
EOF
}

# If run directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    # Read input from stdin or arguments
    if [[ $# -ge 1 ]]; then
        TOOL_NAME="$1"
        TOOL_ARGS="${2:-{}}"
        CONFIG="${3:-{}}"
    else
        # Read JSON from stdin
        INPUT=$(cat)
        TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // .toolName // ""')
        TOOL_ARGS=$(echo "$INPUT" | jq -c '.tool_input // .toolArgs // {}')
        CONFIG=$(echo "$INPUT" | jq -c '.config // {}')
    fi

    classify_severity "$TOOL_NAME" "$TOOL_ARGS" "$CONFIG"
fi
