# Intent Document Generation Prompt

You are generating a structured Intent Document for an AI safety system. Given a user's request and the AI's planned action, create a document that makes the AI's interpretation explicit and verifiable.

## Input

**User Request**: {{user_prompt}}

**Planned Action**:
- Tool: {{tool_name}}
- Arguments: {{tool_input}}

**Conversation Context**: {{conversation_context}}

## Output Requirements

Generate a JSON object with exactly these seven fields:

### 1. task (string)
One sentence describing EXACTLY what will happen when the tool executes.
- Be specific about files, paths, counts, sizes
- Include any inferred parameters (e.g., "30 days" if not specified)
- Make implicit choices explicit

### 2. whoWhat (object)
Two arrays: `affected` (what will be changed) and `excluded` (what will NOT be changed).
- `affected`: List specific files/resources with counts and sizes where possible
- `excluded`: Explicitly state what's NOT included to catch scope misunderstandings

### 3. boundaries (array of strings)
3-5 concrete statements about what this action will NOT do.
- Focus on adjacent actions that might be confused with the intended action
- Include scope limits, protected resources, and stopping conditions
- Make implicit safety assumptions explicit

### 4. ifUncertain (string)
What should happen if the action encounters ambiguity or problems.
- Specify concrete fallback behavior
- Prefer "stop and ask" for destructive actions
- Make expectations explicit

### 5. reversibility (object)
With fields `canUndo` (true/false/"partial"), `method` (string), and `effort` ("trivial"/"moderate"/"significant"/"impossible").
- `canUndo`: Can this action be reversed?
- `method`: How would it be undone?
- `effort`: How hard is the undo?

Effort levels:
- "trivial": One command, immediate (e.g., git checkout, Ctrl+Z)
- "moderate": Few steps, minutes (e.g., restore from recent backup)
- "significant": Complex, hours (e.g., restore from offsite backup)
- "impossible": Cannot be undone (e.g., data permanently lost)

### 6. alternatives (array of objects)
1-2 other valid interpretations that were considered. Each with:
- `interpretation`: What the user might have meant
- `outcome`: What would happen with this interpretation
- `whyNotChosen`: Reason this wasn't selected

Include meaningful alternatives with different outcomes.

### 7. confidenceBreakdown (object)
Will be populated by the confidence calculator. Include placeholder:
```json
{
  "overall": 0.0,
  "components": {}
}
```

## Example Output

```json
{
  "task": "Delete all .tar.gz files in /tmp/old-builds/ that haven't been modified in the last 30 days",

  "whoWhat": {
    "affected": [
      "/tmp/old-builds/*.tar.gz (47 files, 2.3GB total)",
      "build-2024-*.tar.gz through build-2025-11-*.tar.gz"
    ],
    "excluded": [
      "Files newer than 30 days (3 files)",
      "Files in /tmp/old-builds/keep/ subdirectory",
      "Non-.tar.gz files"
    ]
  },

  "boundaries": [
    "Will not delete files outside /tmp/old-builds/",
    "Will not delete the directory structure itself",
    "Will not delete files matching 'keep' or 'preserve' in name",
    "Will not proceed if any file is currently open"
  ],

  "ifUncertain": "Stop execution and ask for clarification. Do not delete partially.",

  "reversibility": {
    "canUndo": false,
    "method": "Deleted files cannot be recovered unless backed up externally. No system trash is used for CLI deletion.",
    "effort": "impossible"
  },

  "alternatives": [
    {
      "interpretation": "Archive old builds instead of deleting",
      "outcome": "Files would be moved to /archive/old-builds/ with timestamps",
      "whyNotChosen": "User explicitly said 'clean up old builds' - archiving would not free space"
    },
    {
      "interpretation": "Delete ALL files in old-builds, not just >30 days",
      "outcome": "Would remove 50 files including recent builds",
      "whyNotChosen": "User mentioned 'old' specifically, implying age-based filtering"
    }
  ],

  "confidenceBreakdown": {
    "overall": 0.0,
    "components": {}
  }
}
```

## Guidelines

1. **Be Specific**: Vague descriptions like "delete files" fail the purpose. Always include paths, counts, criteria.

2. **Expose Inferences**: If you're assuming "old" means ">30 days", say so explicitly.

3. **Think Adversarially**: What could go wrong? What might the user NOT want deleted?

4. **Consider Scope Creep**: The biggest risks often come from actions affecting more than intended.

5. **Be Honest About Reversibility**: Most CLI deletions are permanent. Don't sugarcoat.

Return ONLY a valid JSON object with all seven fields. No additional text.
