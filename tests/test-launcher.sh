#!/bin/bash
# launcher.sh and stage-run.sh with a stub `claude`. Only processes this test started are ever signalled.
. "$(dirname "$0")/assert.sh"; . "$(dirname "$0")/fake-gh.sh"
L="$ROOT/skills/orchestrate/launcher.sh"; S="$ROOT/skills/orchestrate/stage-run.sh"
repo() { git init -q "$1"; git -C "$1" remote add origin "$2"; }

test_launch_status_stop() {
  fake_gh; export MAX_CONCURRENT=1
  printf '#!/bin/bash\necho "$*" >> "%s/calls"\nfor i in $(seq 300); do sleep 0.1; done\n' "$BOX" > "$BOX/bin/claude"; chmod +x "$BOX/bin/claude"
  repo "$BOX/web" git@github.com:acme/web.git
  local out; out=$("$L" launch "$BOX/web" 7 "be brief") || { fail "launch: $out"; return 1; }
  local i; for i in $(seq 50); do [ -s "$BOX/calls" ] && break; sleep 0.1; done  # up to 5 s: a busy machine starts it late
  assert_contains "$(cat "$BOX/calls")" "--agent orchestrator" "runs the orchestrator" || return 1
  assert_contains "$(cat "$BOX/calls")" "be brief" "extra instructions" || return 1
  assert_not_contains "$(cat "$BOX/calls")" "dangerously" "permissions are never skipped by default" || return 1
  assert_contains "$("$L" status acme/web 7)" "running" "status" || return 1
  "$L" launch "$BOX/web" 7 2>/dev/null; assert_eq "$?" 3 "same ticket twice" || return 1
  "$L" launch "$BOX/web" 8 2>/dev/null; assert_eq "$?" 3 "no free slot" || return 1
  "$L" stop acme/web 7 >/dev/null; assert_eq "$?" 0 "stop" || return 1
  for i in $(seq 50); do "$L" status acme/web 7 | grep -q "not running" && break; sleep 0.1; done
  assert_contains "$("$L" status acme/web 7)" "not running" "stopped" || return 1
  "$L" stop acme/web 7 >/dev/null; assert_eq "$?" 1 "nothing left to stop" || return 1
}
test_a_reused_pid_is_not_a_run() {
  fake_gh; mkdir -p "$PIPELINE_STATE_DIR"; echo $$ > "$PIPELINE_STATE_DIR/acme_web-9.pid"
  assert_contains "$("$L" status acme/web 9)" "not running" "this test's own pid is not an orchestrator" || return 1
  "$L" stop acme/web 9 >/dev/null; assert_eq "$?" 1 "and is never killed" || return 1
}
stage_box() {  # a claude that reports a cost and, when $BOX/post exists, posts a marker first
  fake_gh; . "$(dirname "$0")/fake-gh.sh"
  cat > "$BOX/bin/claude" <<C
#!/bin/bash
env | grep '^PIPELINE_' > "$BOX/env"; echo "\$*" > "$BOX/args"
[ -e "$BOX/post" ] && jq -c '. + [{id: 900, created_at: "2000-01-01T00:00:00Z", author_association: "MEMBER", user: {login: "bot"}, body: "**[fullstack-developer] IMPLEMENTED**"}]' "$BOX/comments.json" > "$BOX/n" && mv "$BOX/n" "$BOX/comments.json"
echo '{"result":"done","total_cost_usd":3.5}'
C
  chmod +x "$BOX/bin/claude"; echo tests/a.test.ts > "$BOX/locked"
}
stage() { "$S" --repo acme/web --issue 7 --agent fullstack-developer --lane full "$@" -- "Implement #7"; }
test_stage_run_logs_and_exports() {
  stage_box; touch "$BOX/post"
  assert_eq "$(stage --locked-tests "$BOX/locked")" "done" "prints the final message" || return 1
  local row; row=$(tail -1 "$PIPELINE_LOG_DIR/events.jsonl")
  assert_eq "$(jq -r '"\(.agent) \(.issue) \(.outcome) \(.cost_usd) \(.exit_code)"' <<< "$row")" "fullstack-developer 7 marker 3.5 0" "event row" || return 1
  assert_contains "$(cat "$BOX/env")" "PIPELINE_LOCKED_TESTS_FILE=$BOX/locked" "lock exported" || return 1
  assert_eq "$(cat "$PIPELINE_STATE_DIR/acme_web-7-fullstack-developer.before")" 0 "marker count before the stage" || return 1
  rm "$BOX/post"; stage >/dev/null
  assert_eq "$(tail -1 "$PIPELINE_LOG_DIR/events.jsonl" | jq -r .outcome)" no_marker "a silent stage is recorded as one" || return 1
  assert_not_contains "$(cat "$BOX/env")" "LOCKED_TESTS" "no lock unless asked" || return 1
}
test_cost_ceiling() {
  stage_box; export COST_CEILING_USD=5
  stage >/dev/null; stage >/dev/null
  stage --mode fix >/dev/null; assert_eq "$?" 7 "7.00 spent, ceiling 5: no new fix cycle" || return 1
  stage >/dev/null; assert_eq "$?" 0 "only fix cycles are refused" || return 1
  COST_CEILING_USD=0 stage --mode fix >/dev/null; assert_eq "$?" 0 "0 turns the ceiling off" || return 1
}
test_stage_run_rejects_bad_arguments() {
  "$S" --repo acme/web --issue 7 --agent owner -- x 2>/dev/null; assert_eq "$?" 2 "owner is not a stage" || return 1
  "$S" --repo acme/web --issue x --agent deployer -- x 2>/dev/null; assert_eq "$?" 2 "issue number" || return 1
  "$S" --repo acme/web --issue 7 --agent deployer 2>/dev/null; assert_eq "$?" 2 "no prompt" || return 1
}
for t in test_launch_status_stop test_a_reused_pid_is_not_a_run test_stage_run_logs_and_exports test_cost_ceiling test_stage_run_rejects_bad_arguments; do run_test $t; done
finish
