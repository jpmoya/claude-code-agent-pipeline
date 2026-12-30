#!/bin/bash
# find-duplicates.sh and hooks/dedupe-ticket-guard.sh against a fake search. The tickets are invented (a bookshop app).
. "$(dirname "$0")/assert.sh"
FIND="$ROOT/skills/orchestrate/find-duplicates.sh"
TITLE="Merge gift note and delivery note into one field at checkout"

box() {
  BOX=$(mktemp -d "$TMPDIR/dup.XXXXXX"); mkdir -p "$BOX/bin"
  python3 - "$BOX/search.json" <<'PY'
import json, sys
def it(n, title, body, state="open", pr=False):
    return {"number": n, "title": title, "state": state, "state_reason": None, "pr": pr, "labels": [], "body": body,
            "html_url": "https://github.com/acme/web/issues/%d" % n, "repository_url": "https://api.github.com/repos/acme/web"}
json.dump([
    it(12, "One shared note field at checkout for gift and delivery", "Shoppers type the same note twice at checkout. `CheckoutNotes.tsx`"),
    it(15, "Checkout fails with an expired card", "The payment step shows a blank page."),
    it(18, "Export the monthly sales report as CSV", "Accounting wants a file.", state="closed"),
], open(sys.argv[1], "w"))
PY
  cat > "$BOX/bin/gh" <<GH
#!/bin/bash
echo "\$*" >> "$BOX/gh.log"
[ -e "$BOX/fail" ] && exit 1
case "\$*" in
  "api repos/"*" --jq .full_name") r=\${2#repos/}; echo "\$r" ;;
  "api -X GET search/issues"*) cat "$BOX/search.json" ;;
  *) exit 97 ;;
esac
GH
  chmod +x "$BOX/bin/gh"; export PATH="$BOX/bin:$PATH" DEDUPE_CACHE_DIR="$BOX/cache" DEDUPE_GUARD_LOG="$BOX/guard.log"
}
guard() {  # guard <command> -> exit code; stderr in $ERR
  jq -nc --arg c "$1" --arg d "$BOX" '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d}' | "$ROOT/hooks/dedupe-ticket-guard.sh" > /dev/null 2> "$BOX/err"
  local rc=$?; ERR=$(cat "$BOX/err"); return $rc
}
create() { printf 'gh issue create -R acme/web --title "%s" --body "%s"' "$1" "$2"; }

test_finds_a_reworded_ticket() {
  box; local out rc
  out=$("$FIND" acme/web "$TITLE" "Shoppers type the same note twice."); rc=$?
  assert_eq "$rc" 1 "strong candidate" || return 1
  assert_contains "$out" "STRONG   acme/web#12" "the right one" || return 1
  assert_not_contains "$out" "STRONG   acme/web#15" "same screen, other problem" || return 1
  assert_not_contains "$out" "type the same note" "bodies are never printed" || return 1
}
test_unrelated_and_failed_searches() {
  box; "$FIND" acme/web "Send a reminder before a loan is due" >/dev/null; assert_eq "$?" 0 "nothing similar" || return 1
  box; touch "$BOX/fail"; "$FIND" acme/web "$TITLE" 2>/dev/null; assert_eq "$?" 3 "a failed search is not a clean result" || return 1
  "$FIND" nonsense "" 2>/dev/null; assert_eq "$?" 2 "usage" || return 1
}
test_sibling_repos() {
  box; DEDUPE_REPO_GROUPS="acme/web,acme/api" "$FIND" acme/web "$TITLE" >/dev/null
  assert_contains "$(cat "$BOX/gh.log")" "repo:acme/api" "the sibling is searched too" || return 1
}
test_guard_blocks_until_reviewed() {
  box; guard "$(create "$TITLE" x)"; assert_eq "$?" 2 "first attempt" || return 1
  assert_contains "$ERR" "#12" "lists the candidate" || return 1
  guard "$(create "$TITLE" "Dup-check: reviewed #12")"; assert_eq "$?" 2 "no reason given" || return 1
  guard "$(create "$TITLE" "Dup-check: reviewed #15 - differs because this one is about gift cards")"; assert_eq "$?" 2 "wrong ticket named" || return 1
  guard "$(create "$TITLE" "Dup-check: reviewed #12 - differs because this one only covers gift cards")"; assert_eq "$?" 0 "reviewed, with a reason" || return 1
}
test_guard_other_ways_to_create() {
  box; guard "gh api repos/acme/web/issues -f title=\"$TITLE\" -f body=x"; assert_eq "$?" 2 "gh api" || return 1
  guard "cd /tmp && $(create "$TITLE" x)"; assert_eq "$?" 2 "after another command" || return 1
  touch "$BOX/fail"; export DEDUPE_CACHE_DIR="$BOX/cache2"
  guard "$(create "$TITLE" x)"; assert_eq "$?" 2 "search down: not silently skipped" || return 1
}
test_guard_ignores_everything_else() {
  box; local c
  for c in "gh issue list -R acme/web" "gh api repos/acme/web/issues/12/comments -f body=hi" "grep -rn 'gh issue create' docs" "git commit -m \"docs: gh issue create\""; do
    guard "$c" || { fail "should pass: $c"; return 1; }
  done
  assert_file_absent "$BOX/gh.log" "and never searches" || return 1
}
for t in test_finds_a_reworded_ticket test_unrelated_and_failed_searches test_sibling_repos test_guard_blocks_until_reviewed test_guard_other_ways_to_create test_guard_ignores_everything_else; do run_test $t; done
finish
