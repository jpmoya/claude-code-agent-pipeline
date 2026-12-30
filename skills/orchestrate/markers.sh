#!/bin/bash
# markers.sh: read a ticket's routing markers. This is the only way the orchestrator reads ticket state, so whole
# comments (long reviews, plans, logs) never enter its context.
#
#   markers.sh list  <owner/repo> <issue>            one line per routing marker, oldest first, tab-separated:
#                                                    comment id, created at, author, first line, detail
#   markers.sh count <owner/repo> <issue> <agent>    how many routing markers that agent has posted
#
# detail: for a BLOCKED, its class (line 2, `Blocked on: <class>`; anything unknown is `other`);
#         for a DECISION, the id of the one comment its `Resolves:` line links to (`none` when missing or ambiguous).
#
# Who counts: agent markers only from the repo owner, organisation members and invited collaborators (author association OWNER, MEMBER or COLLABORATOR);
# `[owner]` markers only from a login in PIPELINE_OWNER_LOGINS, and only when the first line is exactly the marker.
# Exit 0 = read worked (even with no markers), 1 = GitHub read failed, 2 = bad arguments.
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config.sh"
usage() { echo "usage: markers.sh list <owner/repo> <issue> | count <owner/repo> <issue> <agent>" >&2; exit 2; }
cmd=${1:-}; repo=${2:-}; n=${3:-}; agent=${4:-}
[[ "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage
case "$n" in ''|*[!0-9]*) usage ;; esac
case "$cmd" in list) ;; count) [ -n "$(markers_for "$agent")" ] || usage ;; *) usage ;; esac

raw=$(gh api "repos/$repo/issues/$n/comments?per_page=100" --paginate 2>/dev/null </dev/null) \
  || { echo "markers.sh: could not read $repo#$n" >&2; exit 1; }
rows=$(printf '%s' "$raw" | jq -rs --arg re "$(marker_re)" --arg classes "$(block_classes)" --arg owners "$PIPELINE_OWNER_LOGINS" '
  def line1: (.body // "") | split("\n")[0] // "" | rtrimstr("\r");
  def rest:  (.body // "") | split("\n")[1:] | map(rtrimstr("\r"));
  ($owners | ascii_downcase | split(" ") | map(select(. != ""))) as $ok
  | (add // []) | sort_by(.id) | .[]
  | select(.author_association | IN("OWNER", "MEMBER", "COLLABORATOR"))
  | line1 as $l | select($l | test($re))
  | (.user.login // "?") as $who
  | select(($l | startswith("**[owner]") | not)
           or (($l | test("\\*\\*[[:space:]]*$")) and ($ok | index($who | ascii_downcase)) != null))
  | (if ($l | test("\\] BLOCKED")) then
       (((rest[0] // "") | capture("^Blocked on: (?<c>[a-z_]+)( |$)")? | .c) // "other") as $c
       | if ($classes | split("|") | index($c)) != null then $c else "other" end
     elif ($l | test("\\] DECISION")) then
       ([rest[] | capture("^Resolves:\\s*\\S*issuecomment-(?<i>[0-9]+)\\s*$")? | .i] | unique) as $ids
       | if ($ids | length) == 1 then $ids[0] else "none" end
     else "" end) as $detail
  | [(.id | tostring), .created_at, $who, ($l | gsub("\t"; " ")), $detail] | join("\t")') \
  || { echo "markers.sh: unexpected answer for $repo#$n" >&2; exit 1; }

if [ "$cmd" = list ]; then [ -z "$rows" ] || printf '%s\n' "$rows"
else printf '%s\n' "$rows" | cut -f4 | grep -cE "$(marker_re "$agent")"; fi
exit 0
