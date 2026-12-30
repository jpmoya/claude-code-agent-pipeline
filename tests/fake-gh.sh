# Sourced by tests: fake_gh installs a `gh` that serves issue comments from $BOX/comments.json and nothing else.
# comment <login> <association> <body> appends one. Touch $BOX/gh-fail to make every call fail.
fake_gh() {
  BOX=$(mktemp -d "$TMPDIR/box.XXXXXX"); mkdir -p "$BOX/bin"; echo '[]' > "$BOX/comments.json"
  cat > "$BOX/bin/gh" <<GH
#!/bin/bash
[ -e "$BOX/gh-fail" ] && { echo "rate limited" >&2; exit 1; }
case "\$1 \$2" in "api repos/"*/issues/*/comments*) ;; *) echo "fake gh: unexpected \$*" >&2; exit 97 ;; esac
f=""; while [ \$# -gt 0 ]; do [ "\$1" = --jq ] && f=\$2; shift; done
if [ -n "\$f" ]; then jq -r "\$f" "$BOX/comments.json"; else cat "$BOX/comments.json"; fi
GH
  chmod +x "$BOX/bin/gh"
  export PATH="$BOX/bin:$PATH" PIPELINE_HOME="$BOX/pipeline" PIPELINE_STATE_DIR="$BOX/pipeline/state" PIPELINE_LOG_DIR="$BOX/pipeline/logs"
}
comment() {
  jq -c --arg u "$1" --arg a "$2" --arg b "$3" \
    '. + [{id: (length + 101), created_at: "2000-01-01T00:00:00Z", author_association: $a, user: {login: $u}, body: $b}]' \
    "$BOX/comments.json" > "$BOX/c.tmp" && mv "$BOX/c.tmp" "$BOX/comments.json"
}
