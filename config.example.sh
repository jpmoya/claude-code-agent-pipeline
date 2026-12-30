# Copy to ~/.agent-pipeline/config.sh and edit. Every value is optional except PIPELINE_OWNER_LOGINS.
# This file is sourced by bash. Do not put tokens in it: the scripts use the login of the `gh` and `claude` commands.

# GitHub logins whose approval comments count (space-separated). Empty = no approval is ever accepted.
# Run the agents under a different GitHub account from these, so an agent cannot approve its own work.
PIPELINE_OWNER_LOGINS="your-github-login"

# Branch that pull requests merge into. If a repo has no such branch, its default branch is used.
PIPELINE_INTEGRATION_BRANCH="staging"

# Orchestrators allowed at once on this machine.
MAX_CONCURRENT=2

# Once a ticket has cost this much (US dollars), no further fix cycle starts. 0 = no ceiling.
COST_CEILING_USD=20

# Extra arguments for every headless `claude` run, split on spaces. A headless run cannot answer permission prompts, so
# list what it may do. Prefer a narrow allow list in your Claude Code settings; use a sandbox or a throwaway machine
# before you consider skipping permission checks altogether.
CLAUDE_PERMISSION_ARGS="--permission-mode acceptEdits"

# Repos of the same product, searched together for duplicate tickets: ';' between groups, ',' within a group.
export DEDUPE_REPO_GROUPS="acme/web,acme/api"

# Where run state and logs live.
# PIPELINE_STATE_DIR="$HOME/.agent-pipeline/state"
# PIPELINE_LOG_DIR="$HOME/.agent-pipeline/logs"
