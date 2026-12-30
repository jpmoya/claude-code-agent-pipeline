#!/bin/bash
# Defaults for the pipeline scripts. Sourced, never run. Your own values go in $PIPELINE_HOME/config.sh
# (copy config.example.sh from the repo root); that file is read first and anything it sets wins.
PIPELINE_HOME="${PIPELINE_HOME:-$HOME/.agent-pipeline}"
[ -f "$PIPELINE_HOME/config.sh" ] && . "$PIPELINE_HOME/config.sh"

PIPELINE_STATE_DIR="${PIPELINE_STATE_DIR:-$PIPELINE_HOME/state}"
PIPELINE_LOG_DIR="${PIPELINE_LOG_DIR:-$PIPELINE_HOME/logs}"
PIPELINE_OWNER_LOGINS="${PIPELINE_OWNER_LOGINS:-}"
PIPELINE_INTEGRATION_BRANCH="${PIPELINE_INTEGRATION_BRANCH:-staging}"
MAX_CONCURRENT="${MAX_CONCURRENT:-2}"
COST_CEILING_USD="${COST_CEILING_USD:-20}"
CLAUDE_PERMISSION_ARGS="${CLAUDE_PERMISSION_ARGS:-}"
export PIPELINE_HOME PIPELINE_STATE_DIR PIPELINE_LOG_DIR PIPELINE_OWNER_LOGINS PIPELINE_INTEGRATION_BRANCH

_PIPELINE_HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../hooks" 2>/dev/null && pwd)"
. "$_PIPELINE_HOOKS/pipeline-markers.sh" || { echo "config.sh: hooks/pipeline-markers.sh not found" >&2; exit 2; }
