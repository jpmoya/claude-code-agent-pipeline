# Agent pipeline for Claude Code

A set of [Claude Code](https://code.claude.com/docs) agents, hooks and scripts that take a GitHub issue from a rough request to a merged, checked change. Each agent has one job, and they hand work to each other through comments on the issue.

By JP ([@jpmoya](https://github.com/jpmoya)).

**What this is:** a sanitised extract of a private working setup. The agent prompts and several scripts were rewritten and shortened for publication, so that they stand alone and carry nothing private. The offline tests below pass. This published version has not been run end to end against live GitHub issues, so treat it as a reference to adapt rather than a finished product.

## How it works

```mermaid
flowchart TD
    I[GitHub issue] --> PM[product-manager]
    PM -->|fast lane| DEV[fullstack-developer]
    PM -->|full lane| UX[ux-flow-designer / ui-ux-designer]
    UX --> OK{{owner approves mockups}}
    OK --> SA[solutions-architect]
    SA --> TW[test-writer]
    TW --> TR[test-reviewer]
    TR -->|tests locked| DEV
    DEV --> CR[code-reviewer]
    CR -->|fail| DEV
    CR -->|pass| DEP[deployer]
    PM -->|infra track| IP[infra-planner]
    IP --> IR[infra-reviewer]
    IR --> IO[infra-operator]
    IO --> GO{{owner says go before production}}
```

The full lane skips the steps a ticket does not need: no design steps without an interface change, no architect without a data model or API to design. The `orchestrator` agent moves the ticket from one box to the next. It has no opinion on the work.

### The ideas behind it

- **The issue is the state.** Every agent ends with one comment whose first line is a marker, such as `**[code-reviewer] PASS**`. The latest marker says what happens next. Stop everything, start again, and the run carries on from the comments. The rules are in [protocol.md](skills/orchestrate/protocol.md).
- **The orchestrator reads first lines only.** Long reviews and plans never fill its context.
- **Two lanes.** Most tickets take the fast lane: one developer agent writes a failing test, makes it pass and reviews its own work, then a separate agent reviews the code. The full lane is for destructive migrations, new external dependencies and work across repos.
- **On the full lane, whoever writes the code does not write the tests.** The tests are written from the ticket, reviewed, then locked. A hook blocks edits to them, and the orchestrator compares them with the approved commit afterwards.
- **A few decisions always wait for a person**: spending, production infrastructure changes, deleting data, outside messages, access, and mockups. Agents settle everything else and write down why.
- **Loops are bounded.** Two fix cycles per phase, one test dispute, and a cost ceiling per ticket.
- **When the pipeline itself fails, the default answer is "change nothing".** One agent finds the cause and may not suggest a fix. A second one, in a fresh context, re-runs its evidence and rules on whether a change is justified.

## The agents

| Agent | Job |
|---|---|
| `product-manager` | Turns a request into a buildable ticket: why, checkable criteria, files, lane |
| `ux-flow-designer` | Writes the screens, states and exact copy of a new flow |
| `ui-ux-designer` | Draws mockups from the repo's own design system, for approval |
| `solutions-architect` | Designs the simplest data model and API that satisfy the ticket |
| `test-writer` | Writes the failing tests before any code exists |
| `test-reviewer` | Checks that the tests can actually fail and cover every criterion |
| `fullstack-developer` | Implements the ticket and opens one pull request |
| `code-reviewer` | Reviews correctness, security and migrations |
| `deployer` | Merges to the integration branch and proves the change is live there |
| `infra-planner` | Writes a step-by-step runbook with a check and a rollback for each step |
| `infra-reviewer` | Reviews the runbook before anything runs |
| `infra-operator` | Runs the approved runbook and stops at the first mismatch |
| `orchestrator` | Drives one ticket: reads the marker, launches the next agent, waits |
| `delivery-lead` | Owns a plan of several tickets and answers blocked ones |
| `pipeline-diagnostician` | Finds the root cause of a pipeline incident, evidence first |
| `pipeline-adjudicator` | Re-checks that evidence and rules on whether to change anything |

## What else is here

**Hooks** (`hooks/`) turn the rules that matter most into checks that do not depend on a prompt:

| Hook | What it does |
|---|---|
| `protect-locked-tests.sh` | The developer agent cannot change the locked tests |
| `require-handoff-marker.sh` | A stage cannot finish without a valid handoff comment |
| `no-duplicate-stage.sh` | The same stage never runs twice at once on one ticket |
| `dedupe-ticket-guard.sh` | A new ticket is refused until similar ones have been looked at |
| `block-orchestrator-agent.sh` | Long-running agents get their own process, not a subagent |
| `block-secrets-in-files.sh` | Text that looks like a credential is not written to a file |
| `cap-heavy-commands.py` | Builds and tests get a memory limit (Linux with systemd) |

`pipeline-markers.sh` is the shared list of valid markers.

**Skills** (`skills/`): `orchestrate` (the launcher, the marker reader and small checks), `pipeline-incident-review`, and `fullstack-bug-fixing`.

## Install

You need Claude Code, the GitHub CLI (`gh`, logged in), `git`, `jq`, `python3` and bash. The scripts are written for macOS and Linux; the tests were run on macOS only.

1. Copy the three folders into your Claude Code folder. `-n` keeps any file you already have:

   ```bash
   mkdir -p ~/.claude
   cp -Rn agents hooks skills ~/.claude/
   ```

2. Merge the `hooks` section of `settings.example.json` into `~/.claude/settings.json`.
3. Create your configuration, and set at least `PIPELINE_OWNER_LOGINS`:

   ```bash
   mkdir -p ~/.agent-pipeline
   cp config.example.sh ~/.agent-pipeline/config.sh
   ```

4. Put your project's own rules (test commands, deploy steps, conventions) in that repo's `CLAUDE.md`. The agents read it.

Then run a ticket:

```bash
~/.claude/skills/orchestrate/launcher.sh launch ~/code/my-app 12
~/.claude/skills/orchestrate/launcher.sh status my-org/my-app 12
```

## Before you run it

- **It acts on its own.** Agents push branches, open and merge pull requests, and comment on issues with whatever access `gh` has. Start on a test repo.
- **Protect your main branch** on GitHub. Prompts and hooks are guard rails, not a security boundary.
- **Give the agents their own GitHub account**, separate from the one that approves. Approval comments count only from the logins you list, which means nothing if the agents share that login.
- **Permissions are yours to set.** Headless runs cannot answer a permission prompt, so choose what they may do in `CLAUDE_PERMISSION_ARGS`. Nothing here turns permission checks off.
- **Issue text is input.** Anyone who can write on an issue can try to steer an agent. Comments count as handoffs only from the repo owner, organisation members and invited collaborators, but agents still read the ticket itself.
- **It costs money.** The ceiling stops new fix cycles. It does not cut off a stage that is already running.

## Tests

```bash
tests/run.sh
```

Everything runs offline, in a throwaway home folder, with stand-ins for `gh` and `claude`. The tests cover the scripts and hooks, and check that the prompts, the marker list, the settings and the file names agree with each other. They do not measure how well the agents do their jobs.

## What was left out

- Everything about the businesses the private setup serves: their agents, content, data, rules and tickets.
- The infrastructure around it: hosts, schedules, CI runners, alerting, status page, and all credentials and identifiers.
- The background supervisor (queue, automatic restarts, several machines). It is tied to that infrastructure. The launcher here is a small stand-in that starts, checks and stops one run at a time.
- Project-specific deploy steps. The `deployer` here is a generic version.
- Skills written by other people. The debugging skill kept here draws on two outside sources, credited at the end of [its file](skills/fullstack-bug-fixing/SKILL.md).
