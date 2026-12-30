#!/bin/bash
# PreToolUse hook (Write|Edit). Refuses to write text that looks like a live credential, whatever the file is.
# A short list of high-confidence patterns: it catches the common accident, it does not replace a scanner such as gitleaks.
TEXT=$(python3 -c "
import sys, json
ti = json.load(sys.stdin).get('tool_input') or {}
print(ti.get('content') or '', ti.get('new_string') or '')" 2>/dev/null)
PATTERNS='(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}|sk_live_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,}|xox[abpr]-[0-9]|-----BEGIN ([A-Z]+ )?PRIVATE KEY'
if printf '%s' "$TEXT" | grep -qE -e "$PATTERNS"; then
  echo "BLOCKED: this text looks like it contains a live credential. Read it from the environment or a secret store instead, and refer to it by name." >&2
  exit 2
fi
exit 0
