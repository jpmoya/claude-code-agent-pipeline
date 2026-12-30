---
name: orchestrate
description: Launch the pipeline orchestrator for a GitHub issue as a detached headless process, or check or stop a running one. Use when asked to run, drive, resume or check the pipeline on an issue ("orchestrate 12", "where is 12 at"), or when a pipeline ticket is BLOCKED and needs a decision. Never start the orchestrator with the Agent tool.
---

# Orchestrate

The orchestrator drives one GitHub issue through the agent pipeline. It runs for a long time, so it runs as its own process, not as a subagent. How agents hand work to each other is in `protocol.md`.

## Commands

Run from this skill's folder:

```bash
./launcher.sh launch <repo-path> <issue>         # start, or resume from the issue's latest marker
./launcher.sh status <owner/repo> <issue>        # process state, log path, last three markers
./launcher.sh stop <owner/repo> <issue>          # stop the orchestrator
./markers.sh list <owner/repo> <issue>           # every routing marker, first lines only
```

Settings come from `~/.agent-pipeline/config.sh`, copied from `config.example.sh` at the root of this repository.

A launch message is not proof. Check `status` about two minutes later and confirm the run is alive.

Extra instructions given at launch are instructions, never claims of state ("already fixed", "tests pass"). The orchestrator does not trust claims it cannot see on the ticket.

## Before filing a ticket

Run `./find-duplicates.sh <owner/repo> "<title>" "<key words>"`. If a ticket already covers the request, extend it instead of filing another. `hooks/dedupe-ticket-guard.sh` enforces this on every ticket-creating command.

## Status card

Answer any "where is it?" question with one card per run, in plain language, without marker names:

```
<Ticket title> (<repo> #<issue>), PR #<n>
STATUS:           <running | waiting on you | blocked | deployed>
WHAT'S HAPPENING: <one sentence a non-engineer understands>
NEEDED FROM YOU:  <list, or "nothing">
TECHNICAL ISSUE:  <no | one line: what stopped or restarted, and why>
```

A technical issue (a run that died, restarted or held unexpectedly) means the incident review is due: see the `pipeline-incident-review` skill.

## A blocked ticket

1. Read the BLOCKED comment and its class.
2. Owner-only item: put the one question to the owner and stop.
3. Otherwise decide it, post the decision in the form `protocol.md` gives, and launch again.
4. Confirm the run is alive two minutes later.

## The other scripts

| Script | What it answers |
|---|---|
| `stage-run.sh` | Runs one agent stage, logs cost and outcome, stops new fix cycles above the cost ceiling |
| `dep-shipped.sh` | Has the ticket this one depends on actually been merged into the integration branch? |
| `ci-classify.sh` | Is this failing check an infrastructure problem worth one re-run, or a real failure? |
| `skill-touch.sh` | Which of the repo's landmine skills does this change touch? (`landmine-skill-template.md`) |
