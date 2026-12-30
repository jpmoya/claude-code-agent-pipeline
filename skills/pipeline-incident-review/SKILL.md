---
name: pipeline-incident-review
description: Runs the pipeline-diagnostician and pipeline-adjudicator review after a pipeline run held, exited or restarted unexpectedly, and acts on the verdict. Use before proposing or filing any incident-driven change to the pipeline itself (agents, hooks or the orchestrate scripts).
---

# Pipeline incident review

When an agent pipeline misbehaves, the tempting move is to add a guard, a timer or a retry next to the defect. Do that a few times and the pipeline is mostly compensating mechanisms. This review exists to make "change nothing" the default answer and to keep whoever wants a fix away from the diagnosis.

Two agents, two separate contexts:

- `pipeline-diagnostician` finds out what happened. Read-only, evidence before any hypothesis, every claim with a command that reproduces it. It proposes no fix.
- `pipeline-adjudicator` never sees that reasoning, only the report. It re-runs every citation, strikes what does not reproduce, and rules on whether anything should change.

## When to run it

- A run held, exited, restarted or stopped without a marker, unexpectedly.
- Before proposing or filing an incident-driven change to `agents/`, `hooks/` or `skills/orchestrate/`. A change the owner asks for directly does not need it.

## How

1. Start `pipeline-diagnostician` with the incident reference (repo and issue, or a time window). Label your own first impressions as unverified. If there is already a proposal, give it only the problem section.
2. Hand its final report **verbatim** to `pipeline-adjudicator` in a fresh context, never a continuation. A summary makes the adjudicator stop.
3. Show the owner the verdict card as written.

## Acting on the verdict

| Verdict | What to do |
|---|---|
| `DO NOW` lines | Carry them out, only on what the incident names |
| Change: no | Nothing to build. Record the verdict on the incident's issue |
| Change: yes, no new mechanism | File one ticket with the card at the top, after a duplicate check |
| Change: yes, needs a new mechanism | A design call: the owner approves before anything is filed |
