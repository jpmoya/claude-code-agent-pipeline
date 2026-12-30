#!/bin/bash
# no-duplicate-stage.sh compares each running stage's OWN ticket, not every #N its prompt mentions. `ps` is faked.
. "$(dirname "$0")/assert.sh"

# nds_run <running-args-or-empty> <new-prompt> [stage]: prints the hook's exit code
nds_run() {
  local d; d=$(mktemp -d "${TMPDIR:-/tmp}/orch-test-nds.XXXXXX")
  printf '%s\n' "$1" > "$d/ps.out"
  printf '#!/bin/bash\ncat "%s/ps.out"\n' "$d" > "$d/ps"; chmod +x "$d/ps"
  local cmd="claude -p --agent ${3:-fullstack-developer} -p \"$2\""
  local json; json=$(python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":sys.argv[1]}}))' "$cmd")
  local rc
  printf '%s' "$json" | PATH="$d:$PATH" bash "$ROOT/hooks/no-duplicate-stage.sh" >/dev/null 2>&1; rc=$?
  rm -rf "$d"
  echo "$rc"
}

test_nds_other_ticket_mentioned_in_note_does_not_block() {
  local run='claude -p --agent fullstack-developer -p Implement issue #8 ... Note: #7 touches the same files ... Issue: #8.'
  assert_eq "$(nds_run "$run" 'Implement issue #7. Issue: #7.')" "0" "running #8 (notes #7) must not block #7" || return 1
}

test_nds_same_ticket_still_blocks() {
  local run='claude -p --agent fullstack-developer -p Implement issue #7 ... Issue: #7.'
  assert_eq "$(nds_run "$run" 'Implement issue #7. Issue: #7.')" "2" "running #7 blocks a second #7" || return 1
}

test_nds_no_issue_line_uses_first_reference() {
  local run='claude -p --agent fullstack-developer -p Implement issue #8 ... Note: #7 touches the same files'
  assert_eq "$(nds_run "$run" 'Implement issue #7.')" "0" "first ref #8 -> not a #7 developer" || return 1
}

test_nds_different_stage_does_not_block() {
  local run='claude -p --agent code-reviewer -p Review issue #7. Issue: #7.'
  assert_eq "$(nds_run "$run" 'Implement issue #7. Issue: #7.')" "0" "reviewer running does not block developer" || return 1
}

test_nds_stage_run_compares_repo_and_issue() {
  local run='bash /x/stage-run.sh --repo acme/web --issue 7 --agent fullstack-developer -- Implement'
  local d='/x/stage-run.sh --repo acme/REPO --issue 7 --agent fullstack-developer -- Implement'
  nds_cmd() {
    local t; t=$(mktemp -d); printf '%s\n' "$run" > "$t/ps.out"; printf '#!/bin/bash\ncat "%s/ps.out"\n' "$t" > "$t/ps"; chmod +x "$t/ps"
    python3 -c 'import json,sys; print(json.dumps({"tool_input":{"command":sys.argv[1]}}))' "$1" | PATH="$t:$PATH" bash "$ROOT/hooks/no-duplicate-stage.sh" >/dev/null 2>&1
    echo $?
  }
  assert_eq "$(nds_cmd "${d/REPO/web}")" "2" "same repo and issue blocks" || return 1
  assert_eq "$(nds_cmd "${d/REPO/api}")" "0" "same number in another repo does not" || return 1
}

run_test test_nds_stage_run_compares_repo_and_issue
run_test test_nds_other_ticket_mentioned_in_note_does_not_block
run_test test_nds_same_ticket_still_blocks
run_test test_nds_no_issue_line_uses_first_reference
run_test test_nds_different_stage_does_not_block
finish
