#!/bin/bash
# launcher.sh: start, inspect or stop the orchestrator of one GitHub issue, as a detached headless process.
#
#   launcher.sh launch <repo-path> <issue> ["extra instructions"]
#   launcher.sh status [<owner/repo> <issue>]      no arguments = every run known on this machine
#   launcher.sh stop   <owner/repo> <issue>        stops the orchestrator; a stage it already started finishes by itself
#
# A run is one ticket: a second launch of a running ticket is refused, and so is a launch above MAX_CONCURRENT. There is no
# queue and no automatic restart here. All progress is in the issue's comments, so launching again resumes where it was.
# Exit: 0 done, 1 no such run, 2 bad arguments, 3 refused (already running, or no free slot).
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/config.sh"
usage() { sed -n '4,6p' "${BASH_SOURCE[0]}" | sed 's/^# *//' >&2; exit 2; }
mkdir -p "$PIPELINE_STATE_DIR" "$PIPELINE_LOG_DIR"

pid_of() { cat "$PIPELINE_STATE_DIR/$1.pid" 2>/dev/null; }
alive() {  # alive <run key>: the recorded process exists and still is an orchestrator (pids get reused)
  local pid; pid=$(pid_of "$1"); [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
  ps -o args= -p "$pid" 2>/dev/null | grep -q -- '--agent orchestrator'
}
running() { local f k n=0; for f in "$PIPELINE_STATE_DIR"/*.pid; do [ -f "$f" ] || continue; k=$(basename "$f" .pid); alive "$k" && n=$((n + 1)); done; echo "$n"; }
check_target() {
  [[ "$1" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || usage
  case "$2" in ''|*[!0-9]*) usage ;; esac
}
show() {
  local k=$1
  if alive "$k"; then echo "$k: running (pid $(pid_of "$k"))"; else echo "$k: not running"; fi
  echo "  log: $PIPELINE_LOG_DIR/$k.log"
}

case "${1:-}" in
  launch)
    path=${2:-}; issue=${3:-}; extra=${4:-}
    [ -d "$path" ] || usage
    repo=$(git -C "$path" remote get-url origin 2>/dev/null | sed -nE 's#^.*github\.com[:/]([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$#\1#p' | sed 's/\.git$//')
    [ -n "$repo" ] || { echo "launcher.sh: $path has no GitHub remote named origin" >&2; exit 2; }
    check_target "$repo" "$issue"
    key=$(run_key "$repo" "$issue")
    alive "$key" && { echo "refused: $repo#$issue is already running (pid $(pid_of "$key"))" >&2; exit 3; }
    n=$(running); [ "$n" -lt "$MAX_CONCURRENT" ] || { echo "refused: $n of $MAX_CONCURRENT slots in use" >&2; exit 3; }
    prompt="Drive the pipeline for issue #$issue of $repo. Pipeline scripts: $HERE. Repo: $repo. Issue: #$issue."
    [ -z "$extra" ] || prompt="$prompt Extra instructions: $extra"
    # shellcheck disable=SC2086  # CLAUDE_PERMISSION_ARGS is meant to be split on spaces
    ( cd "$path" && exec nohup claude --agent orchestrator -p "$prompt" ${CLAUDE_PERMISSION_ARGS:-} </dev/null >> "$PIPELINE_LOG_DIR/$key.log" 2>&1 ) &
    echo $! > "$PIPELINE_STATE_DIR/$key.pid"
    echo "launched $repo#$issue (pid $!). A launch is not proof of progress: check status in a couple of minutes."
    echo "  log: $PIPELINE_LOG_DIR/$key.log" ;;
  status)
    if [ $# -ge 3 ]; then
      check_target "$2" "$3"; key=$(run_key "$2" "$3")
      [ -f "$PIPELINE_STATE_DIR/$key.pid" ] || { echo "no run recorded for $2#$3"; exit 1; }
      show "$key"
      "$HERE/markers.sh" list "$2" "$3" 2>/dev/null | tail -3 | cut -f2,4,5 | sed 's/^/  /'
    else
      found=0
      for f in "$PIPELINE_STATE_DIR"/*.pid; do [ -f "$f" ] || continue; found=1; show "$(basename "$f" .pid)"; done
      [ "$found" = 1 ] || echo "no runs recorded"
    fi ;;
  stop)
    check_target "${2:-}" "${3:-}"; key=$(run_key "$2" "$3")
    alive "$key" || { echo "$2#$3 is not running"; exit 1; }
    kill -TERM "$(pid_of "$key")" && echo "stopped $2#$3" ;;
  *) usage ;;
esac
