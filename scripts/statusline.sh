#!/bin/bash
# ICR Status Line Integration
# Displays ICR status in Claude Code's status line
# Shows: pending checks, session stats, trust mode indicator

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"

# Source library scripts
source "${LIB_DIR}/common.sh" 2>/dev/null || true

# Get session statistics
get_session_stats() {
    local session_id="${1:-}"

    if [[ -z "$session_id" ]]; then
        session_id=$(get_session_id 2>/dev/null || echo "")
    fi

    local receipts_dir="${ICR_RECEIPTS_DIR:-.claude/icr/receipts}"
    local date_str
    date_str=$(date +%Y-%m-%d)
    local session_dir="$receipts_dir/$date_str/session-$session_id"
    local session_meta="$session_dir/session-meta.json"

    if [[ -f "$session_meta" ]]; then
        cat "$session_meta"
    else
        echo '{"receiptCount": 0, "stats": {}}'
    fi
}

# Get trust mode status
get_trust_mode() {
    local state_file="${ICR_STATE_FILE:-.claude/icr/session-state.json}"

    if [[ -f "$state_file" ]]; then
        jq -r '.trustModeEnabled // false' "$state_file"
    else
        echo "false"
    fi
}

# Format status line based on verbosity
format_status_line() {
    local verbosity="${1:-count}"
    local stats="$2"
    local trust_mode="$3"

    local auto_approved
    auto_approved=$(echo "$stats" | jq -r '.stats.autoApproved // 0')

    local ai_reviewed
    ai_reviewed=$(echo "$stats" | jq -r '.stats.aiReviewed // 0')

    local human_reviewed
    human_reviewed=$(echo "$stats" | jq -r '.stats.humanReviewed // 0')

    local blocked
    blocked=$(echo "$stats" | jq -r '.stats.blocked // 0')

    local bypassed
    bypassed=$(echo "$stats" | jq -r '.stats.bypassed // 0')

    local total
    total=$(echo "$stats" | jq -r '.receiptCount // 0')

    local trust_indicator=""
    if [[ "$trust_mode" == "true" ]]; then
        trust_indicator=" [TRUST]"
    fi

    case "$verbosity" in
        count)
            # Simple count format: ICR: 5 [TRUST]
            echo "ICR: $total$trust_indicator"
            ;;

        last-action)
            # Last action format: ICR: 5 (last: AUTO) [TRUST]
            local last_route=""
            if [[ $auto_approved -gt 0 ]]; then
                last_route="AUTO"
            elif [[ $ai_reviewed -gt 0 ]]; then
                last_route="AI"
            elif [[ $human_reviewed -gt 0 ]]; then
                last_route="HUMAN"
            fi
            if [[ -n "$last_route" ]]; then
                echo "ICR: $total (last: $last_route)$trust_indicator"
            else
                echo "ICR: $total$trust_indicator"
            fi
            ;;

        detailed)
            # Detailed format: ICR: 5 | A:3 H:2 B:0 [TRUST]
            local blocked_str=""
            if [[ $blocked -gt 0 ]]; then
                blocked_str=" B:$blocked"
            fi
            local bypassed_str=""
            if [[ $bypassed -gt 0 ]]; then
                bypassed_str=" BP:$bypassed"
            fi
            echo "ICR: $total | A:$auto_approved H:$human_reviewed$blocked_str$bypassed_str$trust_indicator"
            ;;

        *)
            echo "ICR: $total$trust_indicator"
            ;;
    esac
}

# Generate status line output
generate_status_line() {
    local config="${1:-{}}"
    local session_id="${2:-}"

    # Check if status line is enabled
    local enabled
    enabled=$(echo "$config" | jq -r '.statusLine.enabled // true')

    if [[ "$enabled" != "true" ]]; then
        echo ""
        return
    fi

    # Get verbosity level
    local verbosity
    verbosity=$(echo "$config" | jq -r '.statusLine.verbosity // "count"')

    # Check for custom format
    local custom_format
    custom_format=$(echo "$config" | jq -r '.statusLine.customFormat // null')

    # Get session stats
    local stats
    stats=$(get_session_stats "$session_id")

    # Get trust mode
    local trust_mode
    trust_mode=$(get_trust_mode)

    if [[ "$custom_format" != "null" && -n "$custom_format" ]]; then
        # Use custom format (simple variable substitution)
        local total
        total=$(echo "$stats" | jq -r '.receiptCount // 0')
        local auto
        auto=$(echo "$stats" | jq -r '.stats.autoApproved // 0')
        local human
        human=$(echo "$stats" | jq -r '.stats.humanReviewed // 0')
        local blocked
        blocked=$(echo "$stats" | jq -r '.stats.blocked // 0')

        local result="$custom_format"
        result="${result//\{total\}/$total}"
        result="${result//\{auto\}/$auto}"
        result="${result//\{human\}/$human}"
        result="${result//\{blocked\}/$blocked}"
        result="${result//\{trust\}/$trust_mode}"

        echo "$result"
    else
        format_status_line "$verbosity" "$stats" "$trust_mode"
    fi
}

# Main entry point
main() {
    local command="${1:-status}"

    case "$command" in
        status)
            # Load config
            local config
            config=$(load_config 2>/dev/null || echo '{}')

            # Get session ID from args or environment
            local session_id="${2:-}"

            generate_status_line "$config" "$session_id"
            ;;

        stats)
            local session_id="${2:-}"
            get_session_stats "$session_id"
            ;;

        trust)
            get_trust_mode
            ;;

        help)
            cat <<EOF
ICR Status Line

Usage: $0 [command] [session_id]

Commands:
    status [session_id]  Generate status line (default)
    stats [session_id]   Get raw session statistics
    trust                Get trust mode status
    help                 Show this help

Examples:
    $0 status
    $0 stats abc123
    $0 trust
EOF
            ;;

        *)
            generate_status_line '{}' ""
            ;;
    esac
}

# Run main if executed directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
