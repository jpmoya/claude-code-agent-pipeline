#!/bin/bash
# ci-classify.sh: infrastructure or real failure, from a failed-step log.
. "$(dirname "$0")/assert.sh"
cc_expect() {  # cc_expect <log> <expected out> <expected rc>
  local out rc
  out=$(printf '%s\n' "$1" | bash "$ROOT/skills/orchestrate/ci-classify.sh"); rc=$?
  assert_eq "$out" "$2" "class" || return 1
  assert_eq "$rc" "$3" "exit code" || return 1
}

test_cc_container_start() {
  cc_expect $'##[group]Initialize containers\n##[error]Docker create failed: Error response from daemon: Conflict' infra:container_start 0
}
test_cc_oom_137() {
  cc_expect $'> next build\nProcess completed with exit code 137.' infra:oom 0
}
test_cc_oom_killed_word() {
  cc_expect $'> npm run build\nKilled\n##[error]Process completed' infra:oom 0
}
test_cc_enospc() {
  cc_expect $'npm ERR! ENOSPC: no space left\nwrite /tmp/x: No space left on device' infra:enospc 0
}
test_cc_runner_lost() {
  cc_expect $'The runner has received a shutdown signal. This can happen when the runner service is stopped' infra:runner_lost 0
}
test_cc_assertion_is_real() {
  cc_expect $'AssertionError: expected 3 to equal 4\n  at foo.test.ts:10' real 1
}
test_cc_tsc_is_real() {
  cc_expect $'src/a.ts(3,5): error TS2322: Type string is not assignable to number' real 1
}
test_cc_lint_is_real() {
  cc_expect $'/src/a.ts\n  3:1  error  no-unused-vars\n✖ 2 problems (2 errors, 0 warnings)' real 1
}
test_cc_vitest_failure_is_real() {
  cc_expect $' FAIL  src/a.test.ts > adds\nTests  1 failed | 10 passed' real 1
}
test_cc_real_beats_infra() {
  cc_expect $'AssertionError: expected 1 to be 2\nProcess completed with exit code 137.' real 1
}
test_cc_empty_log_is_real() {
  cc_expect '' real 1
}
test_cc_unknown_is_real() {
  cc_expect $'something odd happened' real 1
}

run_test test_cc_container_start
run_test test_cc_oom_137
run_test test_cc_oom_killed_word
run_test test_cc_enospc
run_test test_cc_runner_lost
run_test test_cc_assertion_is_real
run_test test_cc_tsc_is_real
run_test test_cc_lint_is_real
run_test test_cc_vitest_failure_is_real
run_test test_cc_real_beats_infra
run_test test_cc_empty_log_is_real
run_test test_cc_unknown_is_real
finish
