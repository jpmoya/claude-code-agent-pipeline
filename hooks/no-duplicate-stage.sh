#!/bin/bash
# PreToolUse hook (Bash). Never start a second copy of the same stage for the same ticket while one is running here.
# A restarted orchestrator can forget what it already launched; two developers on one branch cost money and corrupt work.
CMD=$(python3 -c "import sys, json; print((json.load(sys.stdin).get('tool_input') or {}).get('command', ''))" 2>/dev/null)
case "$CMD" in *stage-run.sh*"--agent "*|*claude*"--agent "*) ;; *) exit 0 ;; esac

stage_of()  { printf '%s' "$1" | grep -oE -- '--agent [a-z-]+' | head -1 | cut -d' ' -f2; }
repo_of()   { printf '%s' "$1" | grep -oE -- '--repo [A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' | head -1 | cut -d' ' -f2; }
ticket_of() {  # the command's OWN ticket: --issue N, else its last "Issue: #N", else its first #N (a prompt may mention others)
  local t
  t=$(printf '%s' "$1" | grep -oE -- '--issue [0-9]+' | head -1 | grep -oE '[0-9]+')
  [ -n "$t" ] || t=$(printf '%s' "$1" | grep -oE 'Issue: #?[0-9]+' | tail -1 | grep -oE '[0-9]+')
  [ -n "$t" ] || t=$(printf '%s' "$1" | grep -oE '#[0-9]+' | head -1 | grep -oE '[0-9]+')
  printf '%s' "$t"
}

STAGE=$(stage_of "$CMD"); ISSUE=$(ticket_of "$CMD"); REPO=$(repo_of "$CMD")
[ -n "$STAGE" ] && [ -n "$ISSUE" ] && [ "$STAGE" != orchestrator ] || exit 0
while IFS= read -r line; do
  [ "$(stage_of "$line")" = "$STAGE" ] && [ "$(ticket_of "$line")" = "$ISSUE" ] || continue
  other=$(repo_of "$line")
  [ -n "$REPO" ] && [ -n "$other" ] && [ "$REPO" != "$other" ] && continue   # same number, different repo
  echo "BLOCKED: a $STAGE for #$ISSUE is already running on this machine. Poll its log and wait for its marker instead of starting another." >&2
  exit 2
done < <(ps -eo args 2>/dev/null | grep -E '(stage-run\.sh|claude) .*--agent ' | grep -v grep)
exit 0
