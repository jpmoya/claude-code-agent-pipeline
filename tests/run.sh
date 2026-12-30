#!/bin/bash
# Run every offline test. Each file runs in its own throwaway HOME with a minimal PATH, and with `gh` and `claude` replaced by
# stubs that fail loudly, so a test can never reach GitHub, start an agent or touch a real pipeline on this machine.
# Needs bash, git, jq and python3.
cd "$(dirname "$0")" || exit 2
failed=0
for t in test-*.sh; do
  box=$(mktemp -d "${TMPDIR:-/tmp}/agents-test.XXXXXX") || exit 2
  mkdir -p "$box/home" "$box/tmp" "$box/bin"
  for tool in jq python3 git; do p=$(command -v "$tool") && ln -s "$p" "$box/bin/$tool" || { echo "missing: $tool"; exit 2; }; done
  for tool in gh claude; do printf '#!/bin/bash\necho "stub: unexpected %s call: $*" >&2\nexit 97\n' "$tool" > "$box/bin/$tool"; chmod +x "$box/bin/$tool"; done
  echo "== $t"
  env -i HOME="$box/home" TMPDIR="$box/tmp" PATH="$box/bin:/usr/bin:/bin" LC_ALL=en_US.UTF-8 \
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 bash "$t" || failed=1
  rm -rf "${box:?}"
done
[ "$failed" = 0 ] && echo "ALL PASS" || echo "SOME TESTS FAILED"
exit "$failed"
