#!/bin/bash
# stage-run.sh: run ONE agent stage headless and log what it did.
#
#   stage-run.sh --repo <owner/repo> --issue <N> --agent <agent> [--lane fast|full|infra] [--mode <word>]
#                [--locked-tests <file>] -- "<prompt>"
#
# Before: refuses a new fix cycle (--mode fix) once the ticket's logged cost has passed COST_CEILING_USD (exit 7), and
#         records how many routing markers the agent already has, for hooks/require-handoff-marker.sh.
# During: runs `claude --agent <agent> -p "<prompt>"` in the current directory, with the PIPELINE_* variables the hooks read.
# After:  prints the agent's final message and appends a stage_end row to $PIPELINE_LOG_DIR/events.jsonl.
#
# Exit: claude's own exit code; 2 = bad arguments; 7 = cost ceiling. The orchestrator starts this in the background and
# polls, because a stage can outlive any single tool call.
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/config.sh"
usage() { echo "stage-run.sh: $1" >&2; exit 2; }

REPO="" ISSUE="" AGENT="" LANE="" MODE="first" LOCKED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --) shift; break ;;
    --repo|--issue|--agent|--lane|--mode|--locked-tests)
      [ $# -ge 2 ] || usage "$1 needs a value"
      case "$1" in --repo) REPO=$2 ;; --issue) ISSUE=$2 ;; --agent) AGENT=$2 ;; --lane) LANE=$2 ;; --mode) MODE=$2 ;; --locked-tests) LOCKED=$2 ;; esac
      shift 2 ;;
    *) usage "unknown argument: $1" ;;
  esac
done
PROMPT=${1:-}
[[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage "--repo must be owner/repo"
case "$ISSUE" in ''|*[!0-9]*) usage "--issue must be a number" ;; esac
[ -n "$(markers_for "$AGENT")" ] || usage "unknown agent: $AGENT"
case "$AGENT" in owner|orchestrator|delivery-lead) usage "$AGENT is not a stage" ;; esac
[ -n "$PROMPT" ] || usage "no prompt after --"
[ -z "$LOCKED" ] || [ -f "$LOCKED" ] || usage "locked-tests file not found: $LOCKED"

mkdir -p "$PIPELINE_STATE_DIR" "$PIPELINE_LOG_DIR"
EVENTS="$PIPELINE_LOG_DIR/events.jsonl"
KEY="$(run_key "$REPO" "$ISSUE")-$AGENT"

if [ "$MODE" = fix ] && [ -f "$EVENTS" ]; then
  spent=$(jq -rR --arg r "$REPO" --argjson i "$ISSUE" 'fromjson? | select(.event == "stage_end" and .repo == $r and .issue == $i) | .cost_usd // 0' "$EVENTS" \
    | awk '{s += $1} END {printf "%.2f", s}')
  if awk -v s="$spent" -v c="$COST_CEILING_USD" 'BEGIN {exit !(c + 0 > 0 && s + 0 > c + 0)}'; then
    echo "cost ceiling: $REPO#$ISSUE has used \$$spent (ceiling \$$COST_CEILING_USD), no new fix cycle started"
    exit 7
  fi
fi

before=$("$HERE/markers.sh" count "$REPO" "$ISSUE" "$AGENT") || before=""
rm -f "${PIPELINE_STATE_DIR:?}/${KEY:?}.nags" "${PIPELINE_STATE_DIR:?}/${KEY:?}.before"
[ -z "$before" ] || echo "$before" > "$PIPELINE_STATE_DIR/$KEY.before"

export PIPELINE_REPO="$REPO" PIPELINE_ISSUE="$ISSUE" PIPELINE_AGENT="$AGENT"
unset PIPELINE_LOCKED_TESTS_FILE
[ -z "$LOCKED" ] || export PIPELINE_LOCKED_TESTS_FILE="$LOCKED"

out=$(mktemp "$PIPELINE_STATE_DIR/$KEY.out.XXXXXX") || exit 2
child=""
trap '[ -n "$child" ] && kill -TERM "$child" 2>/dev/null' TERM INT HUP
start=$(date +%s)
# CLAUDE_PERMISSION_ARGS is meant to be split on spaces.
# shellcheck disable=SC2086
claude --agent "$AGENT" -p "$PROMPT" --output-format json ${CLAUDE_PERMISSION_ARGS:-} </dev/null > "$out" &
child=$!
wait "$child"; rc=$?
while kill -0 "$child" 2>/dev/null; do wait "$child"; rc=$?; done   # a signal interrupts wait: wait for the real exit
trap - TERM INT HUP

jq -r '.result // empty' "$out" 2>/dev/null || cat "$out"
cost=$(jq -r '.total_cost_usd // empty' "$out" 2>/dev/null)
after=$("$HERE/markers.sh" count "$REPO" "$ISSUE" "$AGENT") || after=""
if [ -z "$before" ] || [ -z "$after" ]; then outcome=marker_unknown
elif [ "$after" -gt "$before" ]; then outcome=marker
elif [ "$rc" -ne 0 ]; then outcome=error
else outcome=no_marker; fi
jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg repo "$REPO" --argjson issue "$ISSUE" --arg agent "$AGENT" --arg lane "$LANE" \
  --arg mode "$MODE" --argjson secs "$(( $(date +%s) - start ))" --argjson rc "$rc" --arg outcome "$outcome" --arg cost "$cost" \
  '{ts: $ts, event: "stage_end", repo: $repo, issue: $issue, agent: $agent, lane: $lane, mode: $mode, duration_s: $secs, exit_code: $rc,
    outcome: $outcome, cost_usd: ($cost | tonumber? // null)}' >> "$EVENTS"
rm -f "${out:?}"
exit "$rc"
