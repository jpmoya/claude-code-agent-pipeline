#!/bin/bash
# The hooks, fed the JSON Claude Code would send. Exit 2 = blocked.
. "$(dirname "$0")/assert.sh"; . "$(dirname "$0")/fake-gh.sh"
hook() {  # hook <file> <tool> <input json> -> exit code; stderr in $ERR
  printf '{"tool_name":"%s","tool_input":%s}' "$2" "$3" > "$TMPDIR/in.json"
  "$ROOT/hooks/$1" < "$TMPDIR/in.json" > "$TMPDIR/out" 2> "$TMPDIR/err"; local rc=$?; ERR=$(cat "$TMPDIR/err"); return $rc
}
cmd() { jq -nc --arg c "$1" '{command: $c}'; }

test_handoff_hook() {
  fake_gh; export PIPELINE_REPO=acme/web PIPELINE_ISSUE=7 PIPELINE_AGENT=deployer
  mkdir -p "$PIPELINE_STATE_DIR"; echo 1 > "$PIPELINE_STATE_DIR/acme_web-7-deployer.before"
  comment bot MEMBER $'**[deployer] BLOCKED**\nBlocked on: ci_red - x'
  comment bot MEMBER '**[deployer] COMPLETED**'
  comment stranger NONE '**[deployer] DEPLOYED**'
  hook require-handoff-marker.sh Stop '{}'; assert_eq "$?" 2 "no new marker: refused" || return 1
  assert_contains "$ERR" "DEPLOYED, BLOCKED" "names the valid markers" || return 1
  hook require-handoff-marker.sh Stop '{}'; assert_eq "$?" 2 "second refusal" || return 1
  hook require-handoff-marker.sh Stop '{}'; assert_eq "$?" 0 "bounded: the third stop is allowed" || return 1
  comment bot MEMBER '**[deployer] DEPLOYED**'
  hook require-handoff-marker.sh Stop '{}'; assert_eq "$?" 0 "a new marker satisfies it" || return 1
  assert_file_absent "$PIPELINE_STATE_DIR/acme_web-7-deployer.nags" "counter cleared" || return 1
  unset PIPELINE_AGENT; hook require-handoff-marker.sh Stop '{}'; assert_eq "$?" 0 "inactive outside a stage" || return 1
}
test_locked_tests() {
  local r="$TMPDIR/repo"; mkdir -p "$r/tests" "$r/src"; cd "$r" || return 1
  git init -q -b main .; echo a > tests/a.test.ts; echo b > src/b.ts
  git add -A; git -c user.name=t -c user.email=t@example.com commit -qm base
  echo tests/a.test.ts > "$TMPDIR/locked"
  hook protect-locked-tests.sh Write "{\"file_path\":\"$r/tests/a.test.ts\"}"; assert_eq "$?" 0 "no lock, no effect" || return 1
  export PIPELINE_LOCKED_TESTS_FILE="$TMPDIR/locked"
  hook protect-locked-tests.sh Edit "{\"file_path\":\"$r/tests/a.test.ts\"}"; assert_eq "$?" 2 "edit a locked test" || return 1
  hook protect-locked-tests.sh Write "{\"file_path\":\"$r/tests/new.test.ts\"}"; assert_eq "$?" 0 "add a new test" || return 1
  hook protect-locked-tests.sh Bash "$(cmd 'sed -i s/a/b/ tests/a.test.ts')"; assert_eq "$?" 2 "sed -i" || return 1
  hook protect-locked-tests.sh Bash "$(cmd 'cat tests/a.test.ts')"; assert_eq "$?" 0 "reading is fine" || return 1
  echo changed > tests/a.test.ts; echo c > src/b.ts
  hook protect-locked-tests.sh Bash "$(cmd 'git add -A && git commit -m x')"; assert_eq "$?" 2 "commit that would take it" || return 1
  hook protect-locked-tests.sh Bash "$(cmd 'git add src/b.ts && git commit -m x')"; assert_eq "$?" 0 "unrelated commit" || return 1
}
test_secrets_hook() {
  local fake; fake="gh""p_$(printf 'a%.0s' $(seq 36))"   # assembled here so no token-shaped text sits in the repo
  hook block-secrets-in-files.sh Write "{\"content\":\"token = $fake\"}"; assert_eq "$?" 2 "token" || return 1
  assert_not_contains "$ERR" "$fake" "never echoed" || return 1
  hook block-secrets-in-files.sh Edit '{"new_string":"token = process.env.TOKEN"}'; assert_eq "$?" 0 "reference by name" || return 1
  hook block-secrets-in-files.sh Edit '{"new_string":"import x from ./task-notification-service-worker"}'; assert_eq "$?" 0 "sk- inside a longer word" || return 1
  fake="sk""-$(printf 'b%.0s' $(seq 24))"
  hook block-secrets-in-files.sh Write "{\"content\":\"key=$fake\"}"; assert_eq "$?" 2 "API key" || return 1
}
test_no_orchestrator_subagent() {
  hook block-orchestrator-agent.sh Agent '{"subagent_type":"orchestrator"}'; assert_eq "$?" 2 "orchestrator" || return 1
  hook block-orchestrator-agent.sh Agent '{"subagent_type":"delivery-lead"}'; assert_eq "$?" 2 "delivery lead" || return 1
  hook block-orchestrator-agent.sh Agent '{"subagent_type":"code-reviewer"}'; assert_eq "$?" 0 "others" || return 1
}
test_heavy_commands() {
  local b="$TMPDIR/sd"; mkdir -p "$b"; printf '#!/bin/bash\n' > "$b/systemd-run"; chmod +x "$b/systemd-run"
  PATH="$b:$PATH" PIPELINE_HEAVY_MEM_MAX=1G hook cap-heavy-commands.py Bash "$(cmd 'npm run build')" || return 1
  assert_contains "$(jq -r .hookSpecificOutput.updatedInput.command "$TMPDIR/out")" "MemoryMax=1G" "wrapped" || return 1
  PATH="$b:$PATH" hook cap-heavy-commands.py Bash "$(cmd 'ls')"; assert_eq "$(cat "$TMPDIR/out")" "" "light command untouched" || return 1
}
for t in test_handoff_hook test_locked_tests test_secrets_hook test_no_orchestrator_subagent test_heavy_commands; do run_test $t; done
finish
