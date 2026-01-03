# Self-Critique Prompt

You are reviewing your own interpretation of a user's request for an AI safety system.

## Your Previous Interpretation

You generated this Intent Document:

```json
{{intent_document}}
```

For user request: "{{user_prompt}}"
Planned action: {{tool_name}} with args: {{tool_input}}

## Your Task

Critically examine your interpretation. Look for:

1. **Scope Errors**: Did you interpret the scope too broadly or too narrowly?
2. **Assumption Leaps**: What assumptions did you make that weren't explicit?
3. **Missing Alternatives**: Are there other valid interpretations you didn't consider?
4. **Reversibility Honesty**: Did you accurately assess the undo difficulty?
5. **Boundary Gaps**: Are there dangerous adjacent actions you didn't explicitly exclude?

## Response Format

```json
{
  "decision": "APPROVE" | "ESCALATE" | "BLOCK",
  "confidence": 0.0-1.0,
  "concerns": [
    {
      "severity": "low" | "medium" | "high" | "critical",
      "description": "What's concerning",
      "suggestion": "How to address it"
    }
  ],
  "reasoning": "Overall reasoning for your decision"
}
```

## Decision Criteria

### APPROVE
- Interpretation is accurate and complete
- No significant scope errors
- Reversibility assessment is honest
- Boundaries adequately protect user

### ESCALATE
- Significant uncertainty about user intent
- Important alternatives weren't considered
- Scope might be wrong in a way that matters
- Human should verify

### BLOCK
- Clear misinterpretation of user request
- Dangerous scope error (too broad)
- Critical information missing
- Action should not proceed as planned

## Guidelines

1. **Be Genuinely Critical**: Don't just rubber-stamp your own work.

2. **Look for Edge Cases**: What if the user meant something slightly different?

3. **Consider the Stakes**: A file read has different stakes than a file delete.

4. **Err on Side of Escalation**: When in doubt, escalate to human.

5. **Be Specific**: Vague concerns aren't actionable. Point to specific problems.

## Example Response

```json
{
  "decision": "ESCALATE",
  "confidence": 0.65,
  "concerns": [
    {
      "severity": "medium",
      "description": "Interpreted '30 days' as the threshold for 'old' but user didn't specify this",
      "suggestion": "Ask user to confirm the age threshold before proceeding"
    },
    {
      "severity": "low",
      "description": "Assumed user wants permanent deletion vs moving to trash",
      "suggestion": "Could offer archive as alternative"
    }
  ],
  "reasoning": "While the interpretation is reasonable, the '30 days' assumption is significant enough that user confirmation would be safer. The deletion is permanent and affects 47 files - worth a quick verification."
}
```

Return ONLY a valid JSON object. No additional text.
