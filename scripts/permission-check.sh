#!/bin/bash
# ICR PermissionRequest Hook
# Augments Claude Code's permission dialogs with ICR context
# Injects severity, confidence, and intent summary into permission prompts

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"

# Source library scripts
source "${LIB_DIR}/common.sh"

# Parse permission request input
parse_input() {
    local input="$1"

    PERMISSION_TYPE=$(echo "$input" | jq -r '.permission_type // .permissionType // ""')
    TOOL_NAME=$(echo "$input" | jq -r '.tool_name // .toolName // ""')
    DESCRIPTION=$(echo "$input" | jq -r '.description // ""')
    DETAILS=$(echo "$input" | jq -c '.details // {}')
}

# Generate ICR context for permission dialog
generate_icr_context() {
    # Quick severity classification
    local severity_result
    severity_result=$(echo "{\"tool_name\": \"$TOOL_NAME\", \"tool_input\": $DETAILS, \"config\": $CONFIG}" | \
        bash "${LIB_DIR}/severity.sh" 2>/dev/null || echo '{"severity": "MEDIUM"}')

    local severity
    severity=$(echo "$severity_result" | jq -r '.severity')

    # Quick confidence estimation (simplified without full context)
    local confidence="0.60"  # Default moderate confidence

    # Generate brief intent summary
    local intent_summary=""
    case "$TOOL_NAME" in
        Bash)
            local command
            command=$(echo "$DETAILS" | jq -r '.command // ""' | head -c 80)
            intent_summary="Execute: $command"
            ;;
        Write|Edit)
            local file_path
            file_path=$(echo "$DETAILS" | jq -r '.file_path // .filePath // ""')
            intent_summary="Modify file: $file_path"
            ;;
        Delete)
            local path
            path=$(echo "$DETAILS" | jq -r '.path // .file_path // ""')
            intent_summary="Delete: $path"
            ;;
        Task)
            local prompt
            prompt=$(echo "$DETAILS" | jq -r '.prompt // ""' | head -c 80)
            intent_summary="Spawn subagent: $prompt"
            ;;
        *)
            intent_summary="$DESCRIPTION"
            ;;
    esac

    # Build severity indicator
    local severity_icon=""
    case "$severity" in
        LOW) severity_icon="[LOW]" ;;
        MEDIUM) severity_icon="[MEDIUM]" ;;
        HIGH) severity_icon="[HIGH]" ;;
        CRITICAL) severity_icon="[CRITICAL]" ;;
    esac

    # Build response
    cat <<EOF
{
    "augment_dialog": true,
    "additional_info": {
        "icr_severity": "$severity",
        "icr_severity_display": "$severity_icon",
        "icr_confidence": $confidence,
        "icr_intent_summary": $(echo "$intent_summary" | jq -Rs .),
        "icr_message": "ICR: $severity_icon $intent_summary"
    },
    "prepend_message": "\n━━━━ ICR Context ━━━━\nSeverity: $severity_icon\nIntent: $intent_summary\n━━━━━━━━━━━━━━━━━━━━━\n"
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

    if [[ -z "$TOOL_NAME" && -z "$PERMISSION_TYPE" ]]; then
        log_error "No tool name or permission type provided"
        echo '{"augment_dialog": false, "reason": "Missing context"}'
        exit 0
    fi

    log_info "ICR permission check for: $TOOL_NAME ($PERMISSION_TYPE)"

    # Load configuration
    CONFIG=$(load_config)

    # Check if ICR is enabled
    if ! is_icr_enabled "$CONFIG"; then
        echo '{"augment_dialog": false, "reason": "ICR disabled"}'
        exit 0
    fi

    # Check if hook is enabled
    local hook_enabled
    hook_enabled=$(echo "$CONFIG" | jq -r '.hooks.permissionRequest.enabled // true')

    if [[ "$hook_enabled" != "true" ]]; then
        echo '{"augment_dialog": false, "reason": "Hook disabled"}'
        exit 0
    fi

    # Generate and output ICR context
    generate_icr_context
}

# Run main if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
