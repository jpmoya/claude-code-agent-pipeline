#!/bin/bash
# Routing-marker vocabulary for the agent pipeline: the single source of truth.
# Sourced by the handoff hook, markers.sh and stage-run.sh, and checked against the agent prompts by tests/test-consistency.sh.
#
# A comment is a routing marker only when its first line is `**[agent] <one of these>` followed by `**`, `:`, a space or
# end of line. Anything else (NOTE, an invented COMPLETED, a status sentence) is inert: it never changes pipeline state and
# never satisfies the handoff hook. Adding a marker to an agent prompt means adding it here too.

pipeline_agents() {
  echo 'product-manager ux-flow-designer ui-ux-designer solutions-architect test-writer test-reviewer fullstack-developer code-reviewer deployer infra-planner infra-reviewer infra-operator orchestrator delivery-lead owner'
}

markers_for() {  # markers_for <agent> -> that agent's routing markers, |-separated (empty = unknown agent)
  case "$1" in
    product-manager)     echo 'READY FOR ARCHITECTURE|READY FOR ENGINEERING|BLOCKED|REJECTED' ;;
    ux-flow-designer)    echo 'USER FLOW READY|NO UX NEEDED|NEEDS PM REVISION|BLOCKED' ;;
    ui-ux-designer)      echo 'MOCKUPS PENDING APPROVAL|BLOCKED' ;;
    solutions-architect) echo 'READY FOR ENGINEERING|NEEDS PM REVISION|SPEC RESOLVED|SPLIT|BLOCKED' ;;
    test-writer)         echo 'TESTS WRITTEN|TEST UPHELD|BLOCKED' ;;
    test-reviewer)       echo 'TESTS APPROVED|TESTS FAIL|PASS|FAIL|BLOCKED' ;;
    fullstack-developer) echo 'IMPLEMENTED|TEST DEFECT|BLOCKED|REJECTED' ;;
    code-reviewer)       echo 'PASS|FAIL|BLOCKED' ;;
    deployer)            echo 'DEPLOYED|BLOCKED' ;;
    infra-planner)       echo 'PLAN READY|BLOCKED' ;;
    infra-reviewer)      echo 'PLAN PASS|PLAN FAIL|BLOCKED' ;;
    infra-operator)      echo 'APPLIED|AWAITING GO|BLOCKED' ;;
    orchestrator)        echo 'BLOCKED' ;;
    delivery-lead)       echo 'DECISION' ;;               # answers a BLOCKED; never answers an owner gate
    owner)               echo 'GO|MOCKUPS APPROVED' ;;    # the human's gates; also restricted by author, see markers.sh
  esac
}

# Class word on line 2 of a BLOCKED comment: `Blocked on: <class> - <one line>`. Anything else reads as `other`.
block_classes() { echo 'ci_pending|ci_red|merge_conflict|needs_owner|dependency|cost_ceiling|other'; }

marker_re() {  # marker_re [agent] -> regex for a valid first line; no agent = any agent, each with its own markers
  local a alt="" m
  if [ -n "${1:-}" ]; then
    m=$(markers_for "$1"); [ -n "$m" ] || m='BLOCKED'
    alt="$1\\] ($m)"
  else
    for a in $(pipeline_agents); do alt="${alt:+$alt|}$a\\] ($(markers_for "$a"))"; done
  fi
  printf '^\\*\\*\\[(%s)(\\*\\*|:| |$)' "$alt"
}

run_key() { printf '%s-%s' "$(printf '%s' "$1" | tr '/' '_')" "$2"; }   # run_key <owner/repo> <issue> -> owner_repo-N
