#!/bin/bash
# markers.sh: which comments count as state, and who may post them.
. "$(dirname "$0")/assert.sh"; . "$(dirname "$0")/fake-gh.sh"
M="$ROOT/skills/orchestrate/markers.sh"

test_only_the_vocabulary_counts() {
  fake_gh
  comment bot MEMBER $'**[code-reviewer] PASS**\nall good'
  comment bot MEMBER '**[code-reviewer] NOTE** still reading'
  comment bot MEMBER '**[code-reviewer] COMPLETED**'
  comment bot MEMBER $'Hello\n**[code-reviewer] PASS**'
  comment bot MEMBER '**[code-reviewer] FAIL: 2 findings**'
  local out; out=$("$M" list acme/web 7)
  assert_eq "$(printf '%s\n' "$out" | cut -f4 | tr '\n' '|')" '**[code-reviewer] PASS**|**[code-reviewer] FAIL: 2 findings**|' "routing markers" || return 1
  assert_eq "$("$M" count acme/web 7 code-reviewer)" 2 "count" || return 1
  assert_eq "$("$M" count acme/web 7 deployer)" 0 "another agent" || return 1
}
test_strangers_and_non_owners_are_ignored() {
  fake_gh; export PIPELINE_OWNER_LOGINS="Boss second"
  comment stranger NONE '**[code-reviewer] PASS**'
  comment bot MEMBER '**[owner] GO**'
  comment boss OWNER '**[owner] GO** maybe later'
  assert_eq "$("$M" list acme/web 7)" "" "none of these count" || return 1
  comment boss OWNER '**[owner] GO**'
  assert_contains "$("$M" list acme/web 7)" '[owner] GO' "the owner's own GO counts" || return 1
  PIPELINE_OWNER_LOGINS="" 
  assert_eq "$("$M" list acme/web 7)" "" "no configured owner: nothing is approved" || return 1
}
test_detail_column() {
  fake_gh
  comment bot MEMBER $'**[deployer] BLOCKED**\nBlocked on: ci_red - unit tests'
  comment bot MEMBER $'**[deployer] BLOCKED**\nBlocked on: vibes - bad'
  comment bot MEMBER '**[deployer] BLOCKED**'
  comment bot MEMBER $'**[delivery-lead] DECISION**\nResolves: https://github.com/acme/web/issues/7#issuecomment-103\nGo on.'
  comment bot MEMBER $'**[delivery-lead] DECISION**\nGo on.'
  assert_eq "$("$M" list acme/web 7 | cut -f5 | tr '\n' '|')" 'ci_red|other|other|103|none|' "details" || return 1
}
test_read_failure_and_bad_arguments() {
  fake_gh; touch "$BOX/gh-fail"
  "$M" list acme/web 7 2>/dev/null; assert_eq "$?" 1 "failed read" || return 1
  "$M" list acme 7 2>/dev/null; assert_eq "$?" 2 "bad repo" || return 1
  "$M" count acme/web 7 nobody 2>/dev/null; assert_eq "$?" 2 "unknown agent" || return 1
}
for t in test_only_the_vocabulary_counts test_strangers_and_non_owners_are_ignored test_detail_column test_read_failure_and_bad_arguments; do run_test $t; done
finish
