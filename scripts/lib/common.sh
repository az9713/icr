#!/bin/bash
# ICR Common Functions
# Shared utilities used across ICR library scripts

set -euo pipefail

# Plugin root directory
PLUGIN_ROOT="${PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

# Default paths
ICR_CONFIG_PATH="${ICR_CONFIG_PATH:-.claude/icr/config.json}"
ICR_DEFAULT_CONFIG="${PLUGIN_ROOT}/config/defaults.json"
ICR_RECEIPTS_DIR="${ICR_RECEIPTS_DIR:-.claude/icr/receipts}"
ICR_STATE_FILE="${ICR_STATE_FILE:-.claude/icr/session-state.json}"

# Logging
ICR_LOG_LEVEL="${ICR_LOG_LEVEL:-INFO}"

log() {
    local level="$1"
    shift
    local message="$*"

    case "$ICR_LOG_LEVEL" in
        DEBUG) ;;
        INFO) [[ "$level" == "DEBUG" ]] && return ;;
        WARN) [[ "$level" == "DEBUG" || "$level" == "INFO" ]] && return ;;
        ERROR) [[ "$level" != "ERROR" ]] && return ;;
    esac

    echo "[ICR:$level] $(date +%H:%M:%S) $message" >&2
}

log_debug() { log DEBUG "$@"; }
log_info() { log INFO "$@"; }
log_warn() { log WARN "$@"; }
log_error() { log ERROR "$@"; }

# Load configuration with defaults
load_config() {
    local config_path="${1:-$ICR_CONFIG_PATH}"

    # Start with defaults
    local config
    if [[ -f "$ICR_DEFAULT_CONFIG" ]]; then
        config=$(cat "$ICR_DEFAULT_CONFIG")
    else
        config='{}'
    fi

    # Merge user config if exists
    if [[ -f "$config_path" ]]; then
        local user_config
        user_config=$(cat "$config_path")
        config=$(echo "$config" | jq --argjson user "$user_config" '. * $user')
    fi

    echo "$config"
}

# Check if jq is available
require_jq() {
    if ! command -v jq &>/dev/null; then
        log_error "jq is required but not installed"
        echo '{"error": "jq not available"}'
        exit 1
    fi
}

# Check if bc is available
require_bc() {
    if ! command -v bc &>/dev/null; then
        log_error "bc is required but not installed"
        echo '{"error": "bc not available"}'
        exit 1
    fi
}

# Safe JSON output (ensures valid JSON even on error)
json_output() {
    local status="$1"
    local message="$2"
    local data="${3:-{}}"

    if [[ "$status" == "success" ]]; then
        echo "$data" | jq --arg msg "$message" '. + {"status": "success", "message": $msg}'
    else
        echo "{\"status\": \"error\", \"error\": \"$message\"}"
    fi
}

# Read JSON from stdin with timeout
read_json_input() {
    local timeout="${1:-5}"

    if [[ -t 0 ]]; then
        # No stdin, return empty object
        echo '{}'
        return 0
    fi

    local input
    if command -v timeout &>/dev/null; then
        input=$(timeout "$timeout" cat 2>/dev/null || echo '{}')
    else
        input=$(cat 2>/dev/null || echo '{}')
    fi

    # Validate JSON
    if echo "$input" | jq -e . >/dev/null 2>&1; then
        echo "$input"
    else
        log_warn "Invalid JSON input, using empty object"
        echo '{}'
    fi
}

# Ensure directory exists
ensure_dir() {
    local dir="$1"
    if [[ ! -d "$dir" ]]; then
        mkdir -p "$dir"
        log_debug "Created directory: $dir"
    fi
}

# Atomic file write
atomic_write() {
    local file="$1"
    local content="$2"

    local temp_file="${file}.tmp.$$"
    echo "$content" > "$temp_file"
    mv "$temp_file" "$file"
}

# Get timestamp
timestamp() {
    date -u +"%Y-%m-%dT%H:%M:%S.000Z"
}

# Get timestamp in milliseconds
timestamp_ms() {
    local ts
    ts=$(date +%s%3N 2>/dev/null || echo "$(date +%s)000")
    echo "$ts"
}

# Generate a simple ID
generate_id() {
    local prefix="${1:-id}"
    echo "${prefix}-$(date +%s)-$(head -c 4 /dev/urandom 2>/dev/null | od -An -tx1 | tr -d ' \n' || echo $RANDOM)"
}

# Check if ICR is enabled
is_icr_enabled() {
    local config="${1:-}"

    if [[ -z "$config" ]]; then
        config=$(load_config)
    fi

    local enabled
    enabled=$(echo "$config" | jq -r '.enabled // true')

    [[ "$enabled" == "true" ]]
}

# Get session ID from environment or generate one
get_session_id() {
    if [[ -n "${CLAUDE_SESSION_ID:-}" ]]; then
        echo "$CLAUDE_SESSION_ID"
    elif [[ -f "$ICR_STATE_FILE" ]]; then
        local session_id
        session_id=$(jq -r '.sessionId // empty' "$ICR_STATE_FILE" 2>/dev/null || echo "")
        if [[ -n "$session_id" && "$session_id" != "null" ]]; then
            echo "$session_id"
            return
        fi
    fi

    # Generate new session ID
    generate_id "session"
}

# Check if running in Claude Code environment
is_claude_code() {
    [[ -n "${CLAUDE_CODE:-}" || -n "${CLAUDE_SESSION_ID:-}" || -d ".claude" ]]
}

# Escape string for JSON
json_escape() {
    local str="$1"
    echo "$str" | jq -Rs '.'
}

# Truncate string to max length
truncate() {
    local str="$1"
    local max_len="${2:-100}"

    if [[ ${#str} -gt $max_len ]]; then
        echo "${str:0:$((max_len-3))}..."
    else
        echo "$str"
    fi
}

# Parse severity level to numeric value
severity_to_number() {
    local severity="$1"
    case "$severity" in
        LOW) echo 1 ;;
        MEDIUM) echo 2 ;;
        HIGH) echo 3 ;;
        CRITICAL) echo 4 ;;
        *) echo 2 ;;  # Default to MEDIUM
    esac
}

# Convert numeric value to severity level
number_to_severity() {
    local num="$1"
    case "$num" in
        1) echo "LOW" ;;
        2) echo "MEDIUM" ;;
        3) echo "HIGH" ;;
        4) echo "CRITICAL" ;;
        *) echo "MEDIUM" ;;
    esac
}

# Compare two severities (returns 1 if first is higher, -1 if lower, 0 if equal)
compare_severity() {
    local sev1="$1"
    local sev2="$2"

    local num1
    local num2
    num1=$(severity_to_number "$sev1")
    num2=$(severity_to_number "$sev2")

    if [[ $num1 -gt $num2 ]]; then
        echo 1
    elif [[ $num1 -lt $num2 ]]; then
        echo -1
    else
        echo 0
    fi
}

# Export functions for use in other scripts
export -f log log_debug log_info log_warn log_error 2>/dev/null || true
export -f load_config require_jq require_bc json_output 2>/dev/null || true
export -f read_json_input ensure_dir atomic_write timestamp timestamp_ms 2>/dev/null || true
export -f generate_id is_icr_enabled get_session_id is_claude_code 2>/dev/null || true
export -f json_escape truncate severity_to_number number_to_severity compare_severity 2>/dev/null || true
