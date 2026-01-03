#!/bin/bash
# ICR Confidence Calculator
# Calculates confidence score (0.0-1.0) using 4 weighted signals:
# - Ambiguity Analysis (30%): How many valid interpretations exist
# - Intent-to-Action Distance (25%): Semantic gap between request and action
# - Historical Patterns (20%): Similarity to past approved patterns
# - Uncertainty Markers (25%): Linguistic signals of uncertainty

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Default weights
DEFAULT_AMBIGUITY_WEIGHT=0.30
DEFAULT_DISTANCE_WEIGHT=0.25
DEFAULT_HISTORICAL_WEIGHT=0.20
DEFAULT_UNCERTAINTY_WEIGHT=0.25

# Ambiguous words and phrases that suggest multiple interpretations
AMBIGUOUS_PATTERNS=(
    "clean up"
    "fix"
    "improve"
    "update"
    "change"
    "modify"
    "adjust"
    "handle"
    "manage"
    "process"
    "organize"
    "refactor"
    "optimize"
    "some"
    "few"
    "various"
    "etc"
    "stuff"
    "things"
)

# Uncertainty markers that reduce confidence
UNCERTAINTY_MARKERS=(
    "maybe"
    "might"
    "could"
    "possibly"
    "probably"
    "I think"
    "I guess"
    "not sure"
    "if possible"
    "try to"
    "attempt"
    "perhaps"
    "somehow"
    "whatever"
    "something like"
)

# High confidence indicators
CONFIDENCE_MARKERS=(
    "exactly"
    "specifically"
    "precisely"
    "must"
    "always"
    "never"
    "only"
    "definitely"
)

# Analyze ambiguity in user prompt
analyze_ambiguity() {
    local user_prompt="$1"
    local prompt_lower
    prompt_lower=$(echo "$user_prompt" | tr '[:upper:]' '[:lower:]')

    local ambiguity_count=0
    local total_patterns=${#AMBIGUOUS_PATTERNS[@]}

    for pattern in "${AMBIGUOUS_PATTERNS[@]}"; do
        if echo "$prompt_lower" | grep -qi "$pattern"; then
            ((ambiguity_count++))
        fi
    done

    # Calculate score: more ambiguous = lower confidence
    # 0 ambiguous patterns = 1.0, many = approaches 0.3
    local score
    if [[ $ambiguity_count -eq 0 ]]; then
        score="1.0"
    else
        # Diminishing returns formula
        score=$(echo "scale=2; 1.0 - (0.7 * $ambiguity_count / ($ambiguity_count + 2))" | bc)
    fi

    local reason=""
    if [[ $ambiguity_count -eq 0 ]]; then
        reason="No ambiguous terms detected"
    elif [[ $ambiguity_count -eq 1 ]]; then
        reason="1 ambiguous term detected"
    else
        reason="$ambiguity_count ambiguous terms detected"
    fi

    echo "{\"score\": $score, \"reason\": \"$reason\", \"ambiguousTermsFound\": $ambiguity_count}"
}

# Calculate intent-to-action distance
calculate_distance() {
    local user_prompt="$1"
    local tool_name="$2"
    local tool_args="$3"

    local prompt_lower
    prompt_lower=$(echo "$user_prompt" | tr '[:upper:]' '[:lower:]')
    local args_lower
    args_lower=$(echo "$tool_args" | tr '[:upper:]' '[:lower:]')

    local score=0.5  # Default middle score

    # Check for direct tool mentions
    local tool_lower
    tool_lower=$(echo "$tool_name" | tr '[:upper:]' '[:lower:]')

    if echo "$prompt_lower" | grep -qi "$tool_lower"; then
        score=$(echo "scale=2; $score + 0.2" | bc)
    fi

    # Check for action verb alignment
    case "$tool_name" in
        Write|Edit)
            if echo "$prompt_lower" | grep -qiE "(write|create|edit|add|put|save)"; then
                score=$(echo "scale=2; $score + 0.2" | bc)
            fi
            ;;
        Bash)
            if echo "$prompt_lower" | grep -qiE "(run|execute|command|shell|terminal)"; then
                score=$(echo "scale=2; $score + 0.2" | bc)
            fi
            ;;
        Delete)
            if echo "$prompt_lower" | grep -qiE "(delete|remove|erase|clean|clear)"; then
                score=$(echo "scale=2; $score + 0.2" | bc)
            fi
            ;;
        Read|Glob|Grep)
            if echo "$prompt_lower" | grep -qiE "(read|find|search|look|check|show)"; then
                score=$(echo "scale=2; $score + 0.2" | bc)
            fi
            ;;
    esac

    # Check for path/file mentions matching args
    local mentioned_files
    mentioned_files=$(echo "$prompt_lower" | grep -oE '[\./a-z0-9_-]+\.[a-z]+' || echo "")

    if [[ -n "$mentioned_files" ]]; then
        for file in $mentioned_files; do
            if echo "$args_lower" | grep -qi "$file"; then
                score=$(echo "scale=2; $score + 0.1" | bc)
                break
            fi
        done
    fi

    # Cap at 1.0
    if (( $(echo "$score > 1.0" | bc -l) )); then
        score="1.0"
    fi

    local reason
    if (( $(echo "$score >= 0.8" | bc -l) )); then
        reason="Direct mapping between request and action"
    elif (( $(echo "$score >= 0.6" | bc -l) )); then
        reason="Reasonable mapping with some inference"
    else
        reason="Significant inference required from request to action"
    fi

    echo "{\"score\": $score, \"reason\": \"$reason\"}"
}

# Analyze historical patterns from recent receipts
analyze_historical() {
    local tool_name="$1"
    local tool_args="$2"
    local receipts_dir="${3:-.claude/icr/receipts}"
    local window_size="${4:-50}"

    # If no receipts directory, return neutral score
    if [[ ! -d "$receipts_dir" ]]; then
        echo '{"score": 0.5, "reason": "No historical data available", "matchCount": 0, "totalChecked": 0}'
        return 0
    fi

    # Find recent receipts
    local recent_receipts
    recent_receipts=$(find "$receipts_dir" -name "*.json" -type f 2>/dev/null | \
        grep -v "index.json" | grep -v "session-meta.json" | \
        sort -r | head -n "$window_size" || echo "")

    if [[ -z "$recent_receipts" ]]; then
        echo '{"score": 0.5, "reason": "No historical data available", "matchCount": 0, "totalChecked": 0}'
        return 0
    fi

    local total_checked=0
    local match_count=0
    local approved_count=0

    # Analyze each receipt for similar patterns
    while IFS= read -r receipt_file; do
        [[ -z "$receipt_file" ]] && continue
        [[ ! -f "$receipt_file" ]] && continue

        ((total_checked++))

        local receipt_tool
        receipt_tool=$(jq -r '.tool.name // ""' "$receipt_file" 2>/dev/null || echo "")

        if [[ "$receipt_tool" == "$tool_name" ]]; then
            ((match_count++))

            local receipt_outcome
            receipt_outcome=$(jq -r '.execution.proceeded // false' "$receipt_file" 2>/dev/null || echo "false")

            if [[ "$receipt_outcome" == "true" ]]; then
                ((approved_count++))
            fi
        fi
    done <<< "$recent_receipts"

    local score=0.5
    local reason

    if [[ $match_count -gt 0 ]]; then
        # Calculate approval rate for this tool
        score=$(echo "scale=2; $approved_count / $match_count" | bc)
        reason="$approved_count/$match_count similar actions approved"
    else
        score=0.5
        reason="No similar actions in history"
    fi

    echo "{\"score\": $score, \"reason\": \"$reason\", \"matchCount\": $match_count, \"totalChecked\": $total_checked}"
}

# Analyze uncertainty markers in user prompt
analyze_uncertainty() {
    local user_prompt="$1"
    local prompt_lower
    prompt_lower=$(echo "$user_prompt" | tr '[:upper:]' '[:lower:]')

    local uncertainty_count=0
    local confidence_count=0

    # Count uncertainty markers
    for marker in "${UNCERTAINTY_MARKERS[@]}"; do
        if echo "$prompt_lower" | grep -qi "$marker"; then
            ((uncertainty_count++))
        fi
    done

    # Count confidence markers
    for marker in "${CONFIDENCE_MARKERS[@]}"; do
        if echo "$prompt_lower" | grep -qi "$marker"; then
            ((confidence_count++))
        fi
    done

    # Calculate score
    local score=0.7  # Default fairly confident

    # Adjust for uncertainty
    score=$(echo "scale=2; $score - ($uncertainty_count * 0.1)" | bc)

    # Adjust for confidence
    score=$(echo "scale=2; $score + ($confidence_count * 0.1)" | bc)

    # Clamp to [0.1, 1.0]
    if (( $(echo "$score < 0.1" | bc -l) )); then
        score="0.1"
    fi
    if (( $(echo "$score > 1.0" | bc -l) )); then
        score="1.0"
    fi

    local reason
    if [[ $uncertainty_count -eq 0 && $confidence_count -gt 0 ]]; then
        reason="Clear, confident language used"
    elif [[ $uncertainty_count -gt 0 ]]; then
        reason="$uncertainty_count uncertainty markers detected"
    else
        reason="Neutral language, no strong signals"
    fi

    echo "{\"score\": $score, \"reason\": \"$reason\", \"uncertaintyMarkers\": $uncertainty_count, \"confidenceMarkers\": $confidence_count}"
}

# Main confidence calculation
calculate_confidence() {
    local user_prompt="$1"
    local tool_name="$2"
    local tool_args="${3:-{}}"
    local config="${4:-{}}"
    local receipts_dir="${5:-.claude/icr/receipts}"

    # Get weights from config or use defaults
    local ambiguity_weight
    local distance_weight
    local historical_weight
    local uncertainty_weight

    ambiguity_weight=$(echo "$config" | jq -r '.confidence.weights.ambiguityAnalysis // '$DEFAULT_AMBIGUITY_WEIGHT'')
    distance_weight=$(echo "$config" | jq -r '.confidence.weights.intentToActionDistance // '$DEFAULT_DISTANCE_WEIGHT'')
    historical_weight=$(echo "$config" | jq -r '.confidence.weights.historicalPatterns // '$DEFAULT_HISTORICAL_WEIGHT'')
    uncertainty_weight=$(echo "$config" | jq -r '.confidence.weights.uncertaintyMarkers // '$DEFAULT_UNCERTAINTY_WEIGHT'')

    local window_size
    window_size=$(echo "$config" | jq -r '.confidence.historicalWindowSize // 50')

    # Calculate each component
    local ambiguity_result
    ambiguity_result=$(analyze_ambiguity "$user_prompt")
    local ambiguity_score
    ambiguity_score=$(echo "$ambiguity_result" | jq -r '.score')

    local distance_result
    distance_result=$(calculate_distance "$user_prompt" "$tool_name" "$tool_args")
    local distance_score
    distance_score=$(echo "$distance_result" | jq -r '.score')

    local historical_result
    historical_result=$(analyze_historical "$tool_name" "$tool_args" "$receipts_dir" "$window_size")
    local historical_score
    historical_score=$(echo "$historical_result" | jq -r '.score')

    local uncertainty_result
    uncertainty_result=$(analyze_uncertainty "$user_prompt")
    local uncertainty_score
    uncertainty_score=$(echo "$uncertainty_result" | jq -r '.score')

    # Calculate weighted average
    local overall
    overall=$(echo "scale=2; \
        ($ambiguity_score * $ambiguity_weight) + \
        ($distance_score * $distance_weight) + \
        ($historical_score * $historical_weight) + \
        ($uncertainty_score * $uncertainty_weight)" | bc)

    # Output complete confidence breakdown
    cat <<EOF
{
    "overall": $overall,
    "components": {
        "ambiguityAnalysis": {
            "score": $ambiguity_score,
            "weight": $ambiguity_weight,
            "reason": $(echo "$ambiguity_result" | jq '.reason')
        },
        "intentToActionDistance": {
            "score": $distance_score,
            "weight": $distance_weight,
            "reason": $(echo "$distance_result" | jq '.reason')
        },
        "historicalPatterns": {
            "score": $historical_score,
            "weight": $historical_weight,
            "reason": $(echo "$historical_result" | jq '.reason')
        },
        "uncertaintyMarkers": {
            "score": $uncertainty_score,
            "weight": $uncertainty_weight,
            "reason": $(echo "$uncertainty_result" | jq '.reason')
        }
    }
}
EOF
}

# If run directly
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    if [[ $# -ge 2 ]]; then
        USER_PROMPT="$1"
        TOOL_NAME="$2"
        TOOL_ARGS="${3:-{}}"
        CONFIG="${4:-{}}"
        RECEIPTS_DIR="${5:-.claude/icr/receipts}"
    else
        INPUT=$(cat)
        USER_PROMPT=$(echo "$INPUT" | jq -r '.user_prompt // .userPrompt // ""')
        TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // .toolName // ""')
        TOOL_ARGS=$(echo "$INPUT" | jq -c '.tool_input // .toolArgs // {}')
        CONFIG=$(echo "$INPUT" | jq -c '.config // {}')
        RECEIPTS_DIR=$(echo "$INPUT" | jq -r '.receipts_dir // ".claude/icr/receipts"')
    fi

    calculate_confidence "$USER_PROMPT" "$TOOL_NAME" "$TOOL_ARGS" "$CONFIG" "$RECEIPTS_DIR"
fi
