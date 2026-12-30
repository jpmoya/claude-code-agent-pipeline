#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2088  # backticks and ~ are literal text being searched for
# skill-touch.sh reports the landmine skills and risk sections a diff touches.
# Hermetic: every repo is a throwaway git repo under mktemp; no other repo is read.
set -u
root="$(cd "$(dirname "$0")/.." && pwd)"
script="$root/skills/orchestrate/skill-touch.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
fail=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
g() { git -C "$repo" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c init.defaultBranch=main "$@" >/dev/null 2>&1; }

# run <base> <head>: sets OUT, ERR, RC
run() { OUT="$("$script" "$repo" "$1" "$2" 2>"$tmp/err")"; RC=$?; ERR="$(cat "$tmp/err")"; }
has()  { printf '%s\n' "$OUT" | grep -qF -- "$2" || { echo "FAIL $1: expected line containing: $2"; echo "  got: $OUT"; fail=1; }; }
hasnt(){ printf '%s\n' "$OUT" | grep -qF -- "$2" && { echo "FAIL $1: unexpected: $2"; echo "  got: $OUT"; fail=1; }; return 0; }
rc0()  { [ "$RC" = 0 ] || { echo "FAIL $1: exit $RC (stderr: $ERR)"; fail=1; }; }
only_none() { [ "$OUT" = "Skills: none apply" ] || { echo "FAIL $1: expected exactly 'Skills: none apply', got: $OUT"; fail=1; }; }

[ -x "$script" ] || { echo "MISSING or not executable: skills/orchestrate/skill-touch.sh"; exit 1; }

# ---- fixture repo -------------------------------------------------------------------------------
repo="$tmp/repo"; mkdir -p "$repo"; g init
mkdir -p "$repo/.claude/skills/alpha" "$repo/.claude/skills/beta" "$repo/.github" "$repo/src/lib" "$repo/src/beta" "$repo/src/feature"
cat >"$repo/.claude/skills/alpha/SKILL.md" <<'EOF'
---
name: alpha
description: Guards the alpha total. Use when touching src/lib/alpha.ts or computeAlphaTotal.
---
# Alpha
## What this is
Rule lives in `src/lib/alpha.ts:130` (alpha.ts) and `helper.ts`, see CLAUDE.md, under `src/feature/`, with `computeAlphaTotal()`
and `alpha_rules.limit`. Noise: `RM`, `IN`, `23514`, `abc_d`, `lowercase`.
## Freshness
Source of truth: `rg -n "computeAlphaTotal" src/wide`
EOF
cat >"$repo/.claude/skills/beta/SKILL.md" <<'EOF'
---
name: beta
description: Guards beta.
---
# Beta
See `src/beta/b.ts` and `betaHandler`.
EOF
cat >"$repo/.github/risk-areas.txt" <<'EOF'
# header comment
[allow]
src/**
docs/**
[risk:8 invoices]
**/*invoice*
[risk:3 integrations]
src/one/*.ts
secrets
docs/later.md # forward
[RISK:4 Auth_v2]
keys/**
[unknown-section]
src/two/**
EOF
echo 'export const a = 1' >"$repo/src/lib/alpha.ts"
echo 'export const b = 1' >"$repo/src/beta/b.ts"
printf 'line1\nconst keep = computeAlphaTotal(0)\nline3\nline4\nline5\nline6\nline7\nline8\nline9\n' >"$repo/src/ctx.ts"
# gamma cites a directory of 30 files and a symbol used in 30 files: both too broad to mean anything (>25 files)
mkdir -p "$repo/.claude/skills/gamma" "$repo/src/many"
printf -- '---\nname: gamma\ndescription: d\n---\nSee `src/many/` and `commonHelper()`.\n' >"$repo/.claude/skills/gamma/SKILL.md"
for n in $(seq 1 30); do echo "export const v$n = commonHelper($n)" >"$repo/src/many/f$n.ts"; done
# delta cites its file only with a line suffix, nowhere else: the hit proves `:130` is stripped
mkdir -p "$repo/.claude/skills/delta" "$repo/src/delta"
printf -- '---\nname: delta\ndescription: d\n---\nSee `src/delta/d.ts:130`.\n' >"$repo/.claude/skills/delta/SKILL.md"
echo 'export const d = 1' >"$repo/src/delta/d.ts"
# epsilon cites code only by `file` → `symbol` anchors; none of its symbols is cited anywhere else.
# `run` is short (no identifier-like filter), `Klass.method()` uses the ASCII arrow and a dotted name, and
# `widgetLoader` is camelCase: as an anchor symbol it must count only on its own file, never repo-wide.
mkdir -p "$repo/.claude/skills/epsilon" "$repo/src/eps"
printf -- '---\nname: epsilon\ndescription: d\n---\nSee `src/eps/e.ts` → `run`, `src/eps/k.ts` -> `Klass.method()` and `src/eps/w.ts`→`widgetLoader`. Flow: `src/eps/a.ts` → `chain.ts`.\n' \
  >"$repo/.claude/skills/epsilon/SKILL.md"
printf 'export const e = 1\nexport function run() {}\n' >"$repo/src/eps/e.ts"
echo 'export class Klass { method() {} }' >"$repo/src/eps/k.ts"
echo 'export const widgetLoader = 1' >"$repo/src/eps/w.ts"
echo 'export const a = 1' >"$repo/src/eps/a.ts"; echo 'export const c = 1' >"$repo/src/eps/chain.ts"
# zeta's only citation is an anchor on gamma's 30-file directory: the breadth filter must drop the anchor too
mkdir -p "$repo/.claude/skills/zeta"
printf -- '---\nname: zeta\ndescription: d\n---\nSee `src/many/` → `zrun`.\n' >"$repo/.claude/skills/zeta/SKILL.md"
g add -A; g commit -m base; g tag base

# case <name>: new branch off base
case_() { g checkout -q -f -B "$1" base; }
commit() { g add -A; g commit -m "$1"; }

case_ cited-path; echo 'export const a = 2' >"$repo/src/lib/alpha.ts"; commit c1
case_ line-suffix; echo 'export const d = 2' >"$repo/src/delta/d.ts"; commit c1b
case_ basename; mkdir -p "$repo/deep/x"; echo x >"$repo/deep/x/helper.ts"; commit c2
case_ dir; mkdir -p "$repo/src/feature/sub"; echo x >"$repo/src/feature/sub/z.ts"; commit c3
case_ symbol; echo 'const t = computeAlphaTotal(1)' >"$repo/src/other.ts"; commit c4
case_ dotted; echo 'select alpha_rules from t' >"$repo/src/q.sql"; commit c4b
case_ context; sed -i.bak 's/line3/line3 changed/' "$repo/src/ctx.ts"; rm -f "$repo/src/ctx.ts.bak"; commit c5
case_ doc-mention; mkdir -p "$repo/docs"; echo 'Calls computeAlphaTotal and betaHandler.' >"$repo/docs/notes.md"; commit c5b
case_ broad; echo 'export const w = commonHelper(99)' >>"$repo/src/many/f1.ts"; commit c5c
case_ claude-md; echo x >"$repo/CLAUDE.md"; commit c5d
case_ file-name; mkdir -p "$repo/src/computeAlphaTotal"; echo 'export {}' >"$repo/src/computeAlphaTotal/x.ts"; commit c5e
case_ anchor-path; sed -i.bak 's/e = 1/e = 2/' "$repo/src/eps/e.ts"; rm -f "$repo/src/eps/e.ts.bak"; commit a1
case_ anchor-symbol; echo 'run()' >>"$repo/src/eps/e.ts"; commit a2
case_ anchor-elsewhere; mkdir -p "$repo/src/other"; echo 'run()' >"$repo/src/other/r.ts"; commit a3
case_ anchor-ascii; echo 'export class Klass { method() { return 1 } }' >"$repo/src/eps/k.ts"; commit a4
case_ anchor-camel-elsewhere; mkdir -p "$repo/src/other"; echo 'widgetLoader()' >"$repo/src/other/x.ts"; commit a5
case_ anchor-split; sed -i.bak 's/e = 1/e = 2/' "$repo/src/eps/e.ts"; rm -f "$repo/src/eps/e.ts.bak"
mkdir -p "$repo/src/other"; echo 'run()' >"$repo/src/other/r.ts"; commit a7
case_ anchor-broad; echo 'zrun()' >>"$repo/src/many/f2.ts"; commit a8
case_ file-arrow; echo 'export const c = 2' >"$repo/src/eps/chain.ts"; commit a6
case_ noise; printf 'RM IN 23514 abc_d lowercase\n' >"$repo/src/noise.ts"; commit c6
case_ updated; echo 'export const a = 3' >"$repo/src/lib/alpha.ts"; echo 'more' >>"$repo/.claude/skills/alpha/SKILL.md"; commit c7
case_ self-edit; echo 'Also `betaHandler` and computeAlphaTotal here.' >>"$repo/.claude/skills/alpha/SKILL.md"; commit c8
case_ command-dir; mkdir -p "$repo/src/wide"; echo x >"$repo/src/wide/a.ts"; commit c9
case_ deleted; g rm -q src/beta/b.ts; commit c10
case_ risk
mkdir -p "$repo/app/x" "$repo/src/one/deep" "$repo/secrets/k" "$repo/docs" "$repo/src/two"
echo x >"$repo/app/x/invoice_calc.ts"; echo x >"$repo/src/InVoice.ts"; echo x >"$repo/src/one/a.ts"
echo x >"$repo/src/one/deep/b.ts"; echo x >"$repo/secrets/k/v.txt"; echo x >"$repo/docs/later.md"
echo x >"$repo/src/allowed.ts"; echo x >"$repo/src/two/t.ts"
echo x >"$repo/.claude/skills/beta/invoice-notes.md"; mkdir -p "$repo/keys"; echo x >"$repo/keys/a.txt"
commit c11
case_ none; echo x >"$repo/src/unrelated.ts"; commit c12
# base-not-worktree: a dirty working-tree skill and an uncommitted routing change must be ignored
case_ dirty; echo x >"$repo/src/dirty.ts"; commit c13
echo 'Cites `src/dirty.ts`.' >>"$repo/.claude/skills/beta/SKILL.md"; echo 'src/dirty.ts' >>"$repo/.github/risk-areas.txt"

# ---- assertions ---------------------------------------------------------------------------------
run base cited-path; rc0 cited-path
has cited-path 'SKILL .claude/skills/alpha/SKILL.md not-updated'
has cited-path 'cited path src/lib/alpha.ts'
hasnt cited-path 'SKILL .claude/skills/beta/'
n=$(printf '%s\n' "$OUT" | grep -o 'cited path' | wc -l | tr -d ' ')
[ "$n" = 1 ] || { echo "FAIL cited-path: one changed file reported $n times (alpha.ts and src/lib/alpha.ts)"; fail=1; }

run base line-suffix; rc0 line-suffix; has line-suffix 'SKILL .claude/skills/delta/SKILL.md not-updated cited path src/delta/d.ts'
# anchors: the path part is a cited path; the symbol counts only on a changed line of that same file
run base anchor-path; rc0 anchor-path
has anchor-path 'SKILL .claude/skills/epsilon/SKILL.md not-updated cited path src/eps/e.ts'
hasnt anchor-path 'anchor '
run base anchor-symbol; rc0 anchor-symbol
has anchor-symbol 'SKILL .claude/skills/epsilon/SKILL.md not-updated'; has anchor-symbol 'anchor src/eps/e.ts → run'
run base anchor-elsewhere; rc0 anchor-elsewhere; only_none anchor-symbol-on-another-file
run base anchor-ascii; rc0 anchor-ascii; has anchor-ascii 'anchor src/eps/k.ts → method'
run base anchor-camel-elsewhere; rc0 anchor-camel-elsewhere; only_none anchor-symbol-is-not-repo-wide
# anchored file changed without `run` while another file's changed line has `run`: still no anchor reason
run base anchor-split; rc0 anchor-split
has anchor-split 'SKILL .claude/skills/epsilon/SKILL.md not-updated cited path src/eps/e.ts'
hasnt anchor-split 'anchor '
# an anchor whose path covers more than 25 files is ignored, like any too-broad citation
run base anchor-broad; rc0 anchor-broad; only_none anchor-path-breadth-filter

# `a.ts` → `chain.ts` names two files (a call chain), not an anchor: chain.ts stays a cited path
run base file-arrow; rc0 file-arrow
has file-arrow 'SKILL .claude/skills/epsilon/SKILL.md not-updated cited path chain.ts (src/eps/chain.ts)'
hasnt file-arrow 'anchor '

run base basename; has basename 'SKILL .claude/skills/alpha/SKILL.md not-updated'; has basename 'deep/x/helper.ts'
run base dir; has dir 'SKILL .claude/skills/alpha/SKILL.md not-updated'; has dir 'src/feature/sub/z.ts'

run base symbol; rc0 symbol
has symbol 'SKILL .claude/skills/alpha/SKILL.md not-updated'; has symbol 'symbol computeAlphaTotal'
run base dotted; has dotted 'symbol alpha_rules'

run base context; only_none context-lines-do-not-match
run base doc-mention; only_none prose-mention-is-not-a-symbol-change
run base broad; only_none broad-citation-and-common-symbol-ignored
run base claude-md; only_none repo-wide-doc-pointer-is-not-a-citation
run base file-name; only_none diff-header-lines-are-not-code
run base noise; rc0 noise; only_none noise-tokens

run base updated; rc0 updated
has updated 'SKILL .claude/skills/alpha/SKILL.md updated'
hasnt updated 'not-updated'

run base self-edit; only_none self-edit-only

run base command-dir; only_none command-directory-not-a-citation

run base deleted; has deleted 'SKILL .claude/skills/beta/SKILL.md not-updated'; has deleted 'src/beta/b.ts'

run base risk; rc0 risk
has risk 'RISK app/x/invoice_calc.ts invoices'
has risk 'RISK src/InVoice.ts invoices'          # case-insensitive, risk wins over [allow]
has risk 'RISK src/one/a.ts integrations'
hasnt risk 'RISK src/one/deep/b.ts'                       # * stays in one segment
has risk 'RISK secrets/k/v.txt integrations'              # a glob matches everything under a matched directory
has risk 'RISK docs/later.md integrations'                # "# forward" stripped
hasnt risk 'RISK src/allowed.ts'                          # [allow] never reported
hasnt risk 'RISK src/two/t.ts'                            # only [risk:N name] sections
hasnt risk 'Skills: none apply'
has risk 'RISK keys/a.txt Auth_v2'                          # section names: any case, digits, underscores
hasnt risk 'RISK .claude/skills/'                       # skills are never reported as risky changes

run base none; rc0 none; only_none no-hits

run base dirty; rc0 dirty; only_none base-not-worktree
g checkout -q -f base

# missing routing file and missing .claude/skills: skip cleanly, exit 0
repo="$tmp/bare"; mkdir -p "$repo/src"; g init; echo x >"$repo/src/a.ts"; g add -A; g commit -m base; g tag base
echo y >"$repo/src/a.ts"; g add -A; g commit -m head
run base HEAD; rc0 missing-both; only_none missing-both
[ -z "$ERR" ] || { echo "FAIL missing-both: unexpected stderr: $ERR"; fail=1; }

repo="$tmp/noroute"; mkdir -p "$repo/.claude/skills/s" "$repo/src"; g init
printf -- '---\nname: s\ndescription: d\n---\nSee `src/a.ts`.\n' >"$repo/.claude/skills/s/SKILL.md"
echo x >"$repo/src/a.ts"; g add -A; g commit -m base; g tag base
echo y >"$repo/src/a.ts"; g add -A; g commit -m head
run base HEAD; rc0 missing-routing; has missing-routing 'SKILL .claude/skills/s/SKILL.md not-updated'

# failure paths: non-zero exit with a stderr message
repo="$tmp/does-not-exist"; run base HEAD
[ "$RC" != 0 ] && [ -n "$ERR" ] || { echo "FAIL bad-repo: exit $RC, stderr '$ERR'"; fail=1; }
repo="$tmp/noroute"; run no-such-ref HEAD
[ "$RC" != 0 ] && [ -n "$ERR" ] || { echo "FAIL bad-ref: exit $RC, stderr '$ERR'"; fail=1; }
OUT="$("$script" 2>"$tmp/err")"; RC=$?
[ "$RC" != 0 ] && [ -s "$tmp/err" ] || { echo "FAIL usage: exit $RC"; fail=1; }
# the failure path's contract: exit 2 and a `skill-touch:` stderr message
if [ "$RC" != 2 ] || ! grep -q '^skill-touch: ' "$tmp/err"; then
  echo "FAIL usage: want exit 2 and 'skill-touch:' stderr, got exit $RC: $(cat "$tmp/err")"; fail=1
fi
repo="$tmp/noroute"; run no-such-ref HEAD
if [ "$RC" != 2 ] || [ "${ERR#skill-touch: }" = "$ERR" ]; then
  echo "FAIL bad-ref: want exit 2 and 'skill-touch:' stderr, got exit $RC: $ERR"; fail=1
fi

[ "$fail" = 0 ] && echo "ok skill-touch"
exit $fail
