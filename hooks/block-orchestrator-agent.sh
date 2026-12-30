#!/bin/bash
# PreToolUse hook (Agent). The orchestrator and the delivery lead run for hours, so they run as the main agent of their own
# headless process. As a subagent they would die when the parent session compacts or exits.
TYPE=$(python3 -c "import sys, json; print((json.load(sys.stdin).get('tool_input') or {}).get('subagent_type', ''))" 2>/dev/null)
case "$TYPE" in
  orchestrator)
    echo "BLOCKED: never start the orchestrator as a subagent, it dies with this session. Use the orchestrate skill: ~/.claude/skills/orchestrate/launcher.sh launch <repo-path> <issue>" >&2
    exit 2 ;;
  delivery-lead)
    echo "BLOCKED: the delivery lead is a long-lived session of its own. Start it in a separate terminal: claude --agent delivery-lead" >&2
    exit 2 ;;
esac
exit 0
