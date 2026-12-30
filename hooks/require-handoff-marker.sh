#!/bin/bash
# Stop / SubagentStop hook. A pipeline stage may not finish until the issue carries a NEW routing marker from that agent.
#
# Active only when stage-run.sh launched the session (PIPELINE_ISSUE, PIPELINE_AGENT and PIPELINE_REPO are set); a session
# you run by hand is never affected. stage-run.sh wrote how many markers the agent had before the stage; this hook counts
# again over REST. Only markers in the agent's own vocabulary count, so an invented status does not satisfy it.
# Bounded: after two refusals the run may stop, so a stuck agent cannot loop forever. A failed read lets it stop.
[ -n "${PIPELINE_ISSUE:-}" ] && [ -n "${PIPELINE_AGENT:-}" ] && [ -n "${PIPELINE_REPO:-}" ] || exit 0
cat >/dev/null
. "$(dirname "$0")/pipeline-markers.sh" || exit 0

STATE="${PIPELINE_STATE_DIR:-$HOME/.agent-pipeline/state}"
KEY="$(run_key "$PIPELINE_REPO" "$PIPELINE_ISSUE")-$PIPELINE_AGENT"
BEFORE_FILE="$STATE/$KEY.before"; NAG_FILE="$STATE/$KEY.nags"
[ -f "$BEFORE_FILE" ] || exit 0
BEFORE=$(cat "$BEFORE_FILE")
VALID=$(markers_for "$PIPELINE_AGENT"); VALID=${VALID:-BLOCKED}

# gh --jq takes no --arg, so the regex is spliced in as a JSON string. --paginate applies the filter page by page:
# emit one line per match and count the lines here.
HITS=$(gh api "repos/$PIPELINE_REPO/issues/$PIPELINE_ISSUE/comments?per_page=100" --paginate \
  --jq ".[] | select(.author_association | IN(\"OWNER\", \"MEMBER\", \"COLLABORATOR\")) | select(.body | split(\"\n\")[0] | test($(marker_re "$PIPELINE_AGENT" | jq -Rs .))) | 1" 2>/dev/null) || exit 0
NOW=$(printf '%s' "$HITS" | grep -c .)
if [ "${NOW:-0}" -gt "$BEFORE" ]; then rm -f "$NAG_FILE"; exit 0; fi

NAGS=$(cat "$NAG_FILE" 2>/dev/null || echo 0)
[ "$NAGS" -ge 2 ] && exit 0
echo $((NAGS + 1)) > "$NAG_FILE"
cat >&2 <<MSG
BLOCKED: $PIPELINE_REPO#$PIPELINE_ISSUE has no new handoff comment from $PIPELINE_AGENT, so the orchestrator cannot see this run.
If work is still going, keep working and post nothing yet. When it is finished, post one comment on the issue whose first
line is **[$PIPELINE_AGENT] <marker>**, using the one marker that is true of this run: ${VALID//|/, }.
Any other first line is ignored. If you cannot finish, use BLOCKED and give the exact reason underneath.
MSG
exit 2
