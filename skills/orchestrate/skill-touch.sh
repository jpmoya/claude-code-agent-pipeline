#!/usr/bin/env bash
# skill-touch.sh <repo-dir> <base> <head>
# Which landmine skills (.claude/skills/*/SKILL.md) and risky areas a change touches.
# A landmine skill is a short note guarding one non-obvious rule in the code (see landmine-skill-template.md).
# .github/risk-areas.txt is optional: sections `[risk:N name]` followed by path globs, one per line.
# Local git only: never fetches, never calls GitHub. Skills and .github/risk-areas.txt are read from the <base>
# commit (git ls-tree / cat-file), never from the working tree. The diff is <base>...<head> (what the branch adds since
# the merge base). Citations are backticked paths (`:130` suffixes, `()`, trailing punctuation stripped; a bare file
# name matches by basename; a directory matches everything under it) and identifier-like backticked symbols (>=6 chars
# with `_`, camelCase, or `name()`), matched against added/removed code lines only (no headers, docs or skills).
# An anchor is a backticked path, `→` or `->`, then a backticked symbol: `src/x.ts` → `fnName`. Its path is a
# cited path; its symbol (`()` stripped, last segment of `A.b`, no identifier-like filter) counts only on an
# added/removed code line of a changed file that matches the anchor's path, never repo-wide.
# A citation or symbol that covers more than 25 files at <base> is ignored as too broad.
# Output, one line per hit:
#   SKILL <path-to-SKILL.md> <updated|not-updated> <reasons: cited path X; anchor X → s; symbol Y>
#   RISK <changed path> <risk section name>      ([risk:N name] sections only, never [allow])
# No hits: exactly `Skills: none apply`. No .claude/skills or no routing file at <base>: that check is skipped.
# Exit 0 with or without hits; 2 on bad arguments, a path that is not a git repo, an unknown ref, or a git failure.
set -uo pipefail

die() { echo "skill-touch: $*" >&2; exit 2; }
[ $# -eq 3 ] || die "usage: skill-touch.sh <repo-dir> <base> <head>"
repo="$1"; base="$2"; head="$3"
[ -d "$repo" ] || die "not a directory: $repo"
git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository: $repo"
for ref in "$base" "$head"; do
  git -C "$repo" rev-parse --verify -q "$ref^{commit}" >/dev/null 2>&1 || die "unknown ref in $repo: $ref"
done
git -C "$repo" merge-base "$base" "$head" >/dev/null 2>&1 || die "no merge base between $base and $head"

exec python3 -I - "$repo" "$base" "$head" <<'PY'
import os, re, subprocess, sys

repo, base, head = sys.argv[1:4]
SKILLS_DIR = ".claude/skills/"
ROUTING = ".github/risk-areas.txt"
# A citation or symbol covering more files than this at <base> is too common to mean "this skill's code changed".
MAX_FILES = 25
EXTS = ("ts tsx js jsx mjs cjs sql sh md mdx json yml yaml py txt toml css scss html swift kt java gradle "
        "plist xml rb go rs").split()


def fail(msg):
    print("skill-touch: " + msg, file=sys.stderr)
    sys.exit(2)


def git(*args, ok=(0,)):
    p = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, errors="replace")
    if p.returncode not in ok:
        fail("git %s failed: %s" % (args[0], p.stderr.strip()[:300]))
    return p


def read_at_base(paths):
    """{path: text} for files at <base>, in one `git cat-file --batch` call."""
    if not paths:
        return {}
    p = subprocess.run(["git", "-C", repo, "cat-file", "--batch"], capture_output=True,
                       input="".join("%s:%s\n" % (base, f) for f in paths).encode())
    if p.returncode != 0:
        fail("git cat-file failed: %s" % p.stderr.decode(errors="replace").strip()[:300])
    out, pos, texts = p.stdout, 0, {}
    for f in paths:
        nl = out.index(b"\n", pos)
        header = out[pos:nl].decode(errors="replace").split()
        if len(header) != 3 or header[1] != "blob":
            fail("cannot read %s at %s" % (f, base))
        size = int(header[2])
        texts[f] = out[nl + 1: nl + 1 + size].decode(errors="replace")
        pos = nl + 1 + size + 1
    return texts


all_base = [f for f in git("ls-tree", "-r", "--name-only", "-z", base).stdout.split("\0") if f]


# ---- the change ----------------------------------------------------------------------------------
rng = "%s...%s" % (base, head)
changed = [p for p in git("diff", "--name-only", "--no-renames", "-z", rng).stdout.split("\0") if p]

# Identifiers on added/removed lines of code. Skills are excluded (a skill's own edit is not a reason to flag
# it) and so is prose (a doc paragraph naming a function is not a change to that function).
NOT_CODE = (":(exclude).claude/skills/**", ":(exclude,glob)**/*.md", ":(exclude,glob)**/*.mdx")
diff = git("diff", "-U0", "--no-renames", "--no-color", "--no-ext-diff", rng, "--", ".", *NOT_CODE).stdout
idents, in_header = {}, False
file_idents, cur = {}, None   # {changed path: identifiers on its added/removed lines}, for anchors
for line in diff.split("\n"):
    if line.startswith("diff --git "):
        in_header, cur = True, None
        continue
    if in_header and line.startswith("--- a/"):
        cur = line[6:]
        continue
    if in_header and line.startswith("+++ b/"):
        cur = line[6:]
        continue
    if line.startswith("@@"):
        in_header = False
        continue
    if in_header or not line[:1] in ("+", "-"):
        continue
    for tok in re.findall(r"[A-Za-z_][A-Za-z0-9_]*", line[1:]):
        idents[tok] = True
        if cur is not None:
            file_idents.setdefault(cur, set()).add(tok)


# ---- glob matching (`**` crosses directories, `*` stays in one segment) ----
def glob_body(g):
    out, i = "", 0
    while i < len(g):
        c = g[i]
        if g.startswith("**/", i):
            out += "(.*/)?"; i += 3; continue
        if g.startswith("**", i):
            out += ".*"; i += 2; continue
        if c == "*":
            out += "[^/]*"
        elif c == "?":
            out += "[^/]"
        else:
            out += re.escape(c)
        i += 1
    return out


def glob_re(g, flags=re.I, anywhere=False):
    return re.compile(("^(?:.*/)?" if anywhere else "^") + glob_body(g) + "(/.*)?$", flags)


# ---- citations in a skill ------------------------------------------------------------------------
def expand_braces(t):
    m = re.search(r"\{([^{}]*)\}", t)
    if not m:
        return [t]
    return [x for alt in m.group(1).split(",") for x in expand_braces(t[:m.start()] + alt + t[m.end():])]


def norm_path(t):
    t = t.strip("'\"()[]<>")
    t = re.sub(r"\(\)$", "", t)
    t = t.rstrip(".,;:!?)")
    t = re.sub(r":\d+(-\d+)?$", "", t)
    t = t.rstrip(".,;:!?)")
    while t.startswith("./"):
        t = t[2:]
    return t.strip("/")


def has_ext(t):
    m = re.search(r"\.([A-Za-z0-9]+)$", t)
    return bool(m) and m.group(1).lower() in EXTS


def path_like(t):
    return bool(t) and "://" not in t and re.fullmatch(r"[\w.\-/*?{},@\[\]]+", t) is not None \
        and re.search(r"[A-Za-z]", t) is not None


def symbols_in(tok):
    t = tok.strip("'\"<>[],;:")
    m = re.fullmatch(r"([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)(\(.*\))?", t)
    if not m:
        return []
    parts, call = m.group(1).split("."), m.group(2) is not None
    out = []
    for i, p in enumerate(parts):
        if (len(p) >= 6 and "_" in p) or re.search(r"[a-z][A-Z]", p) or (call and i == len(parts) - 1):
            out.append(p)
    return out


# Repo-wide docs a skill points at for context ("see CLAUDE.md"): editing them is not a change to the landmine.
NOT_CITATIONS = {"CLAUDE.md", "README.md", "AGENTS.md"}


ANCHOR = re.compile(r"`([^`\n]+)`[ \t]*(?:→|->)[ \t]*`([^`\n]+)`")


def anchor_of(path_span, sym_span):
    """(path, symbol) for a `file` → `symbol` anchor, or None when the two spans are not that shape."""
    p = norm_path(path_span.strip())
    if not (path_like(p) and ("/" in p or has_ext(p))):
        return None
    m = re.fullmatch(r"([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)(\(\))?", sym_span.strip())
    if not m or (m.group(2) is None and has_ext(m.group(1))):   # `a.ts` → `b.ts` is two files, not an anchor
        return None
    return p, m.group(1).split(".")[-1]


def citations(text):
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    paths, syms, anchors = set(), set(), set()

    def take_anchor(m):
        a = anchor_of(m.group(1), m.group(2))
        if a is None:
            return m.group(0)
        for p in expand_braces(a[0]):
            paths.add(p)
            anchors.add((p, a[1]))
        return " "   # an anchor's symbol is never a repo-wide symbol
    text = ANCHOR.sub(take_anchor, text)
    spans = re.findall(r"`([^`\n]+)`", text)
    for span in spans:
        toks = [t for t in re.split(r"[\s|]+", span) if t]
        multi = len(toks) > 1
        for raw in toks:
            p = norm_path(raw)
            if path_like(p) and ("/" in p or has_ext(p)):
                # inside a command or phrase only file paths count, not the directories a command searches
                if multi and not has_ext(p) and "*" not in p:
                    continue
                paths.update(expand_braces(p))
                continue
            syms.update(symbols_in(raw))
    prose = re.sub(r"`[^`\n]+`", " ", text)
    for raw in prose.split():
        p = norm_path(raw)
        if path_like(p) and has_ext(p):
            paths.update(expand_braces(p))
    return paths - NOT_CITATIONS, syms, {a for a in anchors if a[0] not in NOT_CITATIONS}


cited_re = {}
def path_hits(cited, changed_path):
    p = changed_path
    if "*" in cited or "?" in cited:
        if cited not in cited_re:
            cited_re[cited] = glob_re(cited, flags=0, anywhere=True)
        return cited_re[cited].match(p) is not None
    if "/" in cited:
        return p == cited or p.startswith(cited + "/") or p.endswith("/" + cited) or ("/" + cited + "/") in p
    return os.path.basename(p) == cited


lines = []

# ---- SKILL hits ----------------------------------------------------------------------------------
skill_files = [f for f in all_base if re.fullmatch(r"\.claude/skills/[^/]+/SKILL\.md", f)]
base_text = read_at_base(skill_files + ([ROUTING] if ROUTING in all_base else []))
code_changes = [p for p in changed if not p.startswith(SKILLS_DIR)]
cites = {sf: citations(base_text[sf]) for sf in skill_files}

# Breadth filters: a citation that covers more than MAX_FILES files at <base> (`src/lib/**`, `page.tsx`,
# `supabase/migrations`) or a symbol used in more than MAX_FILES files says nothing about one skill's landmine.
base_files = [f for f in all_base if not f.startswith(SKILLS_DIR)]
broad = {}
def too_broad(c):
    if c not in broad:
        n = 0
        for f in base_files:
            if path_hits(c, f):
                n += 1
                if n > MAX_FILES:
                    break
        broad[c] = n > MAX_FILES
    return broad[c]

wanted = sorted({s for _, syms, _ in cites.values() for s in syms if s in idents})
sym_files = {s: set() for s in wanted}
if wanted:
    args = ["grep", "-o", "-w", "-F", "-z", "--no-color"]
    for s in wanted:
        args += ["-e", s]
    out = git(*args, base, "--", ".", *NOT_CODE, ok=(0, 1)).stdout
    for rec in out.split("\n"):
        name, _, match = rec.partition("\0")
        if match in sym_files:
            sym_files[match].add(name)

for sf in sorted(skill_files):
    paths, syms, anchors = cites[sf]
    reasons, covered = [], set()
    for c in sorted(paths, key=lambda c: (-len(c), c)):   # most specific citation first, each file reported once
        hit = [p for p in code_changes if path_hits(c, p) and p not in covered]
        if hit and not too_broad(c):
            covered.update(hit)
            more = " +%d" % (len(hit) - 1) if len(hit) > 1 else ""
            reasons.append("cited path " + c + ("" if hit == [c] else " (%s%s)" % (hit[0], more)))
    for c, s in sorted(anchors):
        if not too_broad(c) and any(path_hits(c, p) and s in file_idents.get(p, ()) for p in code_changes):
            reasons.append("anchor %s → %s" % (c, s))
    for s in sorted(syms):
        if s in sym_files and len(sym_files[s]) <= MAX_FILES:
            reasons.append("symbol " + s)
    if not reasons:
        continue
    skill_dir = sf[: -len("SKILL.md")]
    updated = any(p.startswith(skill_dir) for p in changed)
    shown = "; ".join(reasons[:4]) + ("; +%d more" % (len(reasons) - 4) if len(reasons) > 4 else "")
    lines.append("SKILL %s %s %s" % (sf, "updated" if updated else "not-updated", shown))

# ---- RISK hits -----------------------------------------------------------------------------------
if ROUTING in base_text:
    risk, section = [], None
    for raw in base_text[ROUTING].split("\n"):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("["):
            m = re.fullmatch(r"\[risk:[1-9] ([a-z0-9_-]+)\]", line, re.I)
            section = m.group(1) if m else None
            continue
        if section:
            risk.append((section, glob_re(line)))
    for p in code_changes:   # a skill file is the fix for a risky area, not a risky change itself
        seen = set()
        for name, rx in risk:
            if name not in seen and rx.match(p):
                seen.add(name)
                lines.append("RISK %s %s" % (p, name))

print("\n".join(lines) if lines else "Skills: none apply")
PY
