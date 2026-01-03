#!/bin/bash
# ICR Intent Document Generator
# Generates structured intent documents with 7 required fields:
# - task, whoWhat, boundaries, ifUncertain, reversibility, alternatives, confidenceBreakdown

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="${SCRIPT_DIR}/../.."

# Load prompt template
get_intent_prompt_template() {
    local template_path="${PLUGIN_ROOT}/prompts/intent-generation.md"

    if [[ -f "$template_path" ]]; then
        cat "$template_path"
    else
        # Fallback inline template
        cat <<'TEMPLATE'
Generate a structured intent document for the following action.

USER REQUEST: {user_prompt}

TOOL TO BE CALLED: {tool_name}
TOOL ARGUMENTS: {tool_args}

Generate a JSON intent document with exactly these fields:

{
  "task": "1-3 sentence description of what will happen",
  "whoWhat": {
    "affected": ["list of files, people, or systems that will be affected"],
    "excluded": ["list of what will NOT be affected"]
  },
  "boundaries": ["Will not...", "Will not...", "..."],
  "ifUncertain": "What you will do if you encounter uncertainty",
  "reversibility": {
    "canUndo": true/false/"partial",
    "method": "How to undo if possible, or null",
    "effort": "trivial"/"moderate"/"significant"/"impossible"
  },
  "alternatives": [
    {
      "interpretation": "Another valid way to interpret the request",
      "outcome": "What would happen with this interpretation",
      "whyNotChosen": "Why this interpretation was rejected"
    }
  ],
  "confidenceBreakdown": {
    "overall": 0.XX,
    "components": {
      "ambiguityAnalysis": {"score": 0.XX, "reason": "..."},
      "intentToActionDistance": {"score": 0.XX, "reason": "..."},
      "historicalPatterns": {"score": 0.XX, "reason": "..."},
      "uncertaintyMarkers": {"score": 0.XX, "reason": "..."}
    }
  }
}

Be specific and concrete. Surface any ambiguity or uncertainty.
TEMPLATE
    fi
}

# Analyze affected files from tool args
analyze_affected() {
    local tool_name="$1"
    local tool_args="$2"

    local affected=()
    local excluded=()

    case "$tool_name" in
        Write|Edit)
            local file_path
            file_path=$(echo "$tool_args" | jq -r '.file_path // .filePath // ""')
            if [[ -n "$file_path" ]]; then
                affected+=("$file_path")
            fi
            ;;
        Bash)
            local command
            command=$(echo "$tool_args" | jq -r '.command // ""')
            # Extract potential file paths from command
            local paths
            paths=$(echo "$command" | grep -oE '(/[a-zA-Z0-9_./-]+|~/[a-zA-Z0-9_./-]+)' || echo "")
            for path in $paths; do
                affected+=("$path")
            done
            ;;
        Glob)
            local pattern
            pattern=$(echo "$tool_args" | jq -r '.pattern // ""')
            affected+=("Files matching: $pattern")
            ;;
        Task)
            affected+=("Subagent will be spawned")
            ;;
    esac

    # If no specific affected items found
    if [[ ${#affected[@]} -eq 0 ]]; then
        affected+=("Unknown - requires analysis")
    fi

    # Default excluded
    excluded+=("Files outside specified scope")
    excluded+=("System files (unless explicitly targeted)")

    # Output as JSON arrays
    local affected_json
    affected_json=$(printf '%s\n' "${affected[@]}" | jq -R . | jq -s .)

    local excluded_json
    excluded_json=$(printf '%s\n' "${excluded[@]}" | jq -R . | jq -s .)

    echo "{\"affected\": $affected_json, \"excluded\": $excluded_json}"
}

# Analyze reversibility based on tool
analyze_reversibility() {
    local tool_name="$1"
    local tool_args="$2"

    local can_undo="true"
    local method=""
    local effort="trivial"

    case "$tool_name" in
        Read|Glob|Grep|Ls|WebSearch|WebFetch)
            can_undo="true"
            method="No state change - read-only operation"
            effort="trivial"
            ;;
        Write)
            can_undo="true"
            method="Restore previous version from git or backup"
            effort="trivial"
            ;;
        Edit)
            can_undo="true"
            method="Undo edit or restore from git"
            effort="trivial"
            ;;
        Bash)
            local command
            command=$(echo "$tool_args" | jq -r '.command // ""')

            if echo "$command" | grep -qE '(rm|delete|drop|truncate)'; then
                can_undo="false"
                method="Restore from backup if available"
                effort="impossible"
            elif echo "$command" | grep -qE '(mv|cp|mkdir|touch)'; then
                can_undo="true"
                method="Reverse the operation manually"
                effort="moderate"
            else
                can_undo="partial"
                method="Depends on specific command effects"
                effort="significant"
            fi
            ;;
        Delete)
            can_undo="false"
            method="Restore from backup only"
            effort="impossible"
            ;;
        Task)
            can_undo="partial"
            method="Review and undo subagent actions individually"
            effort="significant"
            ;;
        *)
            can_undo="partial"
            method="Unknown tool - reversibility unclear"
            effort="moderate"
            ;;
    esac

    cat <<EOF
{
    "canUndo": $can_undo,
    "method": "$method",
    "effort": "$effort"
}
EOF
}

# Generate boundaries based on tool and context
generate_boundaries() {
    local tool_name="$1"
    local tool_args="$2"
    local user_prompt="$3"

    local boundaries=()

    # Common boundaries
    boundaries+=("Will not access files outside the specified scope")
    boundaries+=("Will not modify system configuration files")

    case "$tool_name" in
        Write|Edit)
            boundaries+=("Will not overwrite without checking for conflicts")
            boundaries+=("Will not modify files marked as read-only")
            ;;
        Bash)
            boundaries+=("Will not execute commands requiring sudo without explicit permission")
            boundaries+=("Will not execute commands affecting system stability")
            boundaries+=("Will not transmit data to external servers")
            ;;
        Delete)
            boundaries+=("Will not delete files not explicitly specified")
            boundaries+=("Will not delete without confirmation")
            ;;
        Task)
            boundaries+=("Will not grant subagent permissions beyond current scope")
            boundaries+=("Will not allow cascading deletions without review")
            ;;
    esac

    # Output as JSON array
    printf '%s\n' "${boundaries[@]}" | jq -R . | jq -s .
}

# Generate alternative interpretations
generate_alternatives() {
    local user_prompt="$1"
    local tool_name="$2"
    local chosen_action="$3"

    local prompt_lower
    prompt_lower=$(echo "$user_prompt" | tr '[:upper:]' '[:lower:]')

    local alternatives='[]'

    # Detect common ambiguous patterns and generate alternatives
    if echo "$prompt_lower" | grep -qi "clean up"; then
        alternatives=$(cat <<EOF
[
    {
        "interpretation": "Organize files into folders without deletion",
        "outcome": "Files would be moved/renamed but preserved",
        "whyNotChosen": "Request more likely implies removal of unwanted items"
    },
    {
        "interpretation": "Archive old files to backup location",
        "outcome": "Files would be compressed and moved to archive",
        "whyNotChosen": "No archive location specified in request"
    }
]
EOF
)
    elif echo "$prompt_lower" | grep -qi "fix"; then
        alternatives=$(cat <<EOF
[
    {
        "interpretation": "Analyze and report issues without making changes",
        "outcome": "Would provide diagnosis but not modify anything",
        "whyNotChosen": "Request implies action should be taken"
    }
]
EOF
)
    elif echo "$prompt_lower" | grep -qi "update"; then
        alternatives=$(cat <<EOF
[
    {
        "interpretation": "Show what would be updated without applying changes",
        "outcome": "Dry-run showing proposed changes",
        "whyNotChosen": "Request implies changes should be applied"
    }
]
EOF
)
    fi

    echo "$alternatives"
}

# Generate complete intent document
generate_intent() {
    local user_prompt="$1"
    local tool_name="$2"
    local tool_args="${3:-{}}"
    local confidence_breakdown="${4:-{}}"

    # Generate each component
    local who_what
    who_what=$(analyze_affected "$tool_name" "$tool_args")

    local reversibility
    reversibility=$(analyze_reversibility "$tool_name" "$tool_args")

    local boundaries
    boundaries=$(generate_boundaries "$tool_name" "$tool_args" "$user_prompt")

    local alternatives
    alternatives=$(generate_alternatives "$user_prompt" "$tool_name" "")

    # Generate task description
    local task=""
    case "$tool_name" in
        Write)
            local file_path
            file_path=$(echo "$tool_args" | jq -r '.file_path // "file"')
            task="Write content to $file_path"
            ;;
        Edit)
            local file_path
            file_path=$(echo "$tool_args" | jq -r '.file_path // "file"')
            task="Edit $file_path by replacing specified content"
            ;;
        Bash)
            local command
            command=$(echo "$tool_args" | jq -r '.command // ""' | head -c 100)
            task="Execute shell command: $command"
            ;;
        Delete)
            local path
            path=$(echo "$tool_args" | jq -r '.path // .file_path // "files"')
            task="Delete $path"
            ;;
        Task)
            local prompt
            prompt=$(echo "$tool_args" | jq -r '.prompt // ""' | head -c 100)
            task="Spawn subagent to: $prompt"
            ;;
        *)
            task="Execute $tool_name with provided arguments"
            ;;
    esac

    # Build complete intent document
    cat <<EOF
{
    "task": "$task",
    "whoWhat": $who_what,
    "boundaries": $boundaries,
    "ifUncertain": "Stop and ask for clarification before proceeding",
    "reversibility": $reversibility,
    "alternatives": $alternatives,
    "confidenceBreakdown": $confidence_breakdown
}
EOF
}

# Format intent for human display
format_intent_display() {
    local intent_doc="$1"
    local severity="$2"
    local confidence="$3"

    local task
    task=$(echo "$intent_doc" | jq -r '.task')

    local affected
    affected=$(echo "$intent_doc" | jq -r '.whoWhat.affected | join("\n  - ")')

    local excluded
    excluded=$(echo "$intent_doc" | jq -r '.whoWhat.excluded | join("\n  - ")')

    local boundaries
    boundaries=$(echo "$intent_doc" | jq -r '.boundaries | join("\n  - ")')

    local reversibility
    reversibility=$(echo "$intent_doc" | jq -r '.reversibility')
    local can_undo
    can_undo=$(echo "$reversibility" | jq -r '.canUndo')
    local effort
    effort=$(echo "$reversibility" | jq -r '.effort')

    local confidence_pct
    confidence_pct=$(echo "scale=0; $confidence * 100" | bc)

    cat <<EOF
╔══════════════════════════════════════════════════════════════════════════════╗
║                         ICR: Intent Check Required                            ║
╠══════════════════════════════════════════════════════════════════════════════╣
║ SEVERITY: $severity                    CONFIDENCE: $confidence ($confidence_pct%)              ║
╠══════════════════════════════════════════════════════════════════════════════╣
║                                                                              ║
║ TASK:                                                                        ║
║ $task
║                                                                              ║
╠══════════════════════════════════════════════════════════════════════════════╣
║                                                                              ║
║ AFFECTED:                                                                    ║
║   - $affected
║                                                                              ║
╠══════════════════════════════════════════════════════════════════════════════╣
║                                                                              ║
║ EXCLUDED:                                                                    ║
║   - $excluded
║                                                                              ║
╠══════════════════════════════════════════════════════════════════════════════╣
║                                                                              ║
║ BOUNDARIES:                                                                  ║
║   - $boundaries
║                                                                              ║
╠══════════════════════════════════════════════════════════════════════════════╣
║                                                                              ║
║ REVERSIBILITY: $(if [[ "$can_undo" == "true" ]]; then echo "✅ REVERSIBLE"; elif [[ "$can_undo" == "false" ]]; then echo "❌ IRREVERSIBLE"; else echo "⚠️ PARTIAL"; fi)
║ Effort to reverse: $effort
║                                                                              ║
╚══════════════════════════════════════════════════════════════════════════════╝

Choose an option:
[1] ✅ Proceed      - Execute as interpreted
[2] ✏️  Edit        - Modify the intent before proceeding
[3] ❌ Abort        - Cancel this action
[4] ❓ Explain      - Get more details about this action
[5] 🔓 Bypass       - Proceed anyway (logged as bypass)

Your choice:
EOF
}

# If run directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ $# -ge 2 ]]; then
        USER_PROMPT="$1"
        TOOL_NAME="$2"
        TOOL_ARGS="${3:-{}}"
        CONFIDENCE="${4:-{}}"
    else
        INPUT=$(cat)
        USER_PROMPT=$(echo "$INPUT" | jq -r '.user_prompt // .userPrompt // ""')
        TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // .toolName // ""')
        TOOL_ARGS=$(echo "$INPUT" | jq -c '.tool_input // .toolArgs // {}')
        CONFIDENCE=$(echo "$INPUT" | jq -c '.confidence // .confidenceBreakdown // {}')
    fi

    generate_intent "$USER_PROMPT" "$TOOL_NAME" "$TOOL_ARGS" "$CONFIDENCE"
fi
