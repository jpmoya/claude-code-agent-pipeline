#!/bin/bash
# The prompts, the marker vocabulary, the settings and the files must agree with each other.
. "$(dirname "$0")/assert.sh"; . "$ROOT/hooks/pipeline-markers.sh"
cd "$ROOT" || exit 2

test_every_marker_in_the_prompts_is_in_the_vocabulary() {
  local bad=0 line agent marker
  while IFS= read -r line; do
    agent=${line%%]*}; agent=${agent#**\*\*[}; marker=${line#*] }; marker=${marker%\*\**}; marker=${marker%%:*}
    [ "$marker" = NOTE ] && continue
    case "|$(markers_for "$agent")|" in *"|$marker|"*) ;; *) fail "not in pipeline-markers.sh: [$agent] $marker"; bad=1 ;; esac
  done < <(grep -rhoE '\*\*\[[a-z-]+\] [A-Z][A-Za-z ]*(: n findings)?\*\*' agents skills hooks README.md | grep -v '\[agent-name\]' | sort -u)
  return $bad
}
test_every_marker_in_the_vocabulary_is_documented() {
  local a m bad=0
  for a in $(pipeline_agents); do
    [ "$a" = owner ] && continue
    while IFS= read -r m; do grep -qF "**[$a] $m" "agents/$a.md" || { fail "agents/$a.md never mentions $m"; bad=1; }; done < <(markers_for "$a" | tr '|' '\n')
  done
  return $bad
}
test_every_marker_is_routed() {  # every marker word a stage can post appears in the orchestrator's prompt
  local a m bad=0
  for a in $(pipeline_agents); do
    while IFS= read -r m; do grep -qF "$m" agents/orchestrator.md || { fail "orchestrator does not route [$a] $m"; bad=1; }; done < <(markers_for "$a" | tr '|' '\n')
  done
  return $bad
}
test_frontmatter() {
  local f n bad=0
  for f in agents/*.md skills/*/SKILL.md; do
    case "$f" in agents/*) n=$(basename "$f" .md) ;; *) n=$(basename "$(dirname "$f")") ;; esac
    [ "$(sed -n 1p "$f")" = '---' ] && [ "$(sed -n 2p "$f")" = "name: $n" ] && sed -n 3p "$f" | grep -q '^description: ' || { fail "$f: frontmatter"; bad=1; }
    sed -n 3p "$f" | sed 's/^description: //' | grep -qE ': ' && { fail "$f: an unquoted ': ' breaks the YAML"; bad=1; }
  done
  return $bad
}
test_named_files_exist() {  # every path of this repo named in a document, hook or settings file
  local p bad=0
  while IFS= read -r p; do [ -e "$p" ] || { fail "missing: $p"; bad=1; }; done < <(
    { grep -rhoE '(~/\.claude/)?(agents|hooks|tests|skills/[a-z-]+)/[A-Za-z0-9_.-]+\.(md|sh|py)' README.md agents skills hooks settings.example.json config.example.sh | sed 's#^~/\.claude/##'
      grep -hoE '`[a-z-]+\.(sh|md)`' skills/orchestrate/*.md agents/*.md | tr -d '`' | sed 's#^#skills/orchestrate/#' | grep -vE '/(config\.example\.sh)$'
    } | sort -u)
  return $bad
}
test_scripts_parse() {
  local f bad=0
  for f in hooks/*.sh skills/*/*.sh tests/*.sh config.example.sh; do bash -n "$f" || bad=1; done
  python3 -c 'import ast,sys; [ast.parse(open(f).read()) for f in sys.argv[1:]]' hooks/*.py || bad=1
  python3 -m json.tool settings.example.json >/dev/null || bad=1
  return $bad
}
for t in test_every_marker_in_the_prompts_is_in_the_vocabulary test_every_marker_in_the_vocabulary_is_documented test_every_marker_is_routed test_frontmatter test_named_files_exist test_scripts_parse; do run_test $t; done
finish
