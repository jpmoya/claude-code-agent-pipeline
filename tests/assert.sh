# Small assert helpers for the test files (bash 3.2 compatible). Source this, define test functions, call `run_test <name>` for
# each, and end with `finish`. A test prints nothing when it passes; on the first broken assertion it calls fail and returns 1.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ASSERT_PASS=0
ASSERT_FAIL=0
ASSERT_FAIL_NAMES=""

fail() {  # fail <message...>: prints and returns 1; caller's test function should `return 1` right after
  printf '    FAIL: %s\n' "$*" >&2
  return 1
}

assert_eq() {  # assert_eq <actual> <expected> <label>
  if [ "$1" != "$2" ]; then fail "$3: expected [$2] got [$1]"; return 1; fi
}

assert_ne() {
  if [ "$1" = "$2" ]; then fail "$3: expected not [$2] but got it"; return 1; fi
}

assert_contains() {  # assert_contains <haystack> <needle> <label>
  case "$1" in
    *"$2"*) return 0 ;;
    *) fail "$3: expected to find [$2] in:
$1"; return 1 ;;
  esac
}

assert_not_contains() {
  case "$1" in
    *"$2"*) fail "$3: did NOT expect to find [$2] in:
$1"; return 1 ;;
    *) return 0 ;;
  esac
}

assert_exit0() {  # assert_exit0 <exit-code> <label>
  if [ "$1" -ne 0 ]; then fail "$2: expected exit 0, got $1"; return 1; fi
}

assert_file_exists() {
  if [ ! -e "$1" ]; then fail "$2: expected file to exist: $1"; return 1; fi
}

assert_file_absent() {
  if [ -e "$1" ]; then fail "$2: expected file to be absent: $1"; return 1; fi
}

assert_lt() {  # assert_lt <a> <b> <label>: integer compare, a < b
  if [ "$1" -ge "$2" ]; then fail "$3: expected $1 < $2"; return 1; fi
}

assert_le() {
  if [ "$1" -gt "$2" ]; then fail "$3: expected $1 <= $2"; return 1; fi
}

# run_test <name>: calls the shell function named <name>, tallies pass/fail, never aborts the suite.
run_test() {
  local name=$1
  printf '  - %s ... ' "$name"
  if "$name"; then
    printf 'ok\n'
    ASSERT_PASS=$((ASSERT_PASS + 1))
  else
    printf 'FAIL\n'
    ASSERT_FAIL=$((ASSERT_FAIL + 1))
    ASSERT_FAIL_NAMES="$ASSERT_FAIL_NAMES $name"
  fi
}

finish() { [ "$ASSERT_FAIL" -eq 0 ] && return 0; echo "  failed:$ASSERT_FAIL_NAMES"; exit 1; }
