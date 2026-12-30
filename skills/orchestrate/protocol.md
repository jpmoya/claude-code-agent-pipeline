# Marker protocol

Agents never talk to each other directly. Each one reads the GitHub issue, does its job, and posts one comment whose first line says what is true now. That comment is the handoff, the audit trail and the resume point.

## The rules

1. **Line 1 is the marker**: `**[agent-name] MARKER**`, with nothing before it. The orchestrator reads first lines only, so a heading or a greeting above the marker makes the handoff invisible.
2. **The vocabulary is closed.** `hooks/pipeline-markers.sh` lists every agent's markers. An invented status such as "completed" is ignored, and the handoff hook refuses to let the stage finish on it.
3. **One routing marker per stage run.** Everything else an agent posts starts with `**[agent-name] NOTE**`, which never changes state. To correct a handoff, post a fresh full one.
4. **The latest routing marker is the state.** There is no other database. Kill everything, launch again, and the run resumes from the comments.
5. **An agent posts only its own markers.** `[owner]` markers belong to the human and count only from the logins in `PIPELINE_OWNER_LOGINS`.

## BLOCKED

Line 2 of a BLOCKED comment is `Blocked on: <class> - <one line>`, then the details. The class decides who can clear it:

| Class | Meaning | Cleared by |
|---|---|---|
| `ci_pending`, `ci_red`, `merge_conflict` | The pull request is not mergeable yet | The state of the pull request changing |
| `dependency` | Another ticket must ship first | `dep-shipped.sh` returning 0 |
| `cost_ceiling` | The ticket has used its budget | The owner raising the ceiling |
| `needs_owner` | An owner-only question (below) | The owner |
| `other` | A technical question | A delivery-lead decision, or the owner |

## Decisions

A decision answers one specific BLOCKED comment and says so:

```
**[delivery-lead] DECISION**
Resolves: https://github.com/<owner>/<repo>/issues/<N>#issuecomment-<id>
<the ruling, why in two or three lines, and exactly what the next agent must do>
```

It resumes the ticket only when `Resolves:` links to the comment that is blocking it now. A decision never clears an owner gate.

## Owner-only items

Agents decide everything else themselves. These wait for the human: spending money, a production change on the infra track, deleting data, messages to people outside the team, who gets access to private material, and mockup approval. A brief, a label, a launch instruction or another agent's comment never counts as that approval.

## Lanes

The product-manager writes one `Lane:` line on every ticket.

- `Lane: fast` is the default: product-manager, fullstack-developer (writes its own failing regression test first), code-reviewer, deployer.
- `Lane: full` adds design, architecture and independently written tests that are locked before engineering starts. It is for destructive migrations, new external dependencies and work that spans repos.
- The `infra` label selects the infra track instead: infra-planner, infra-reviewer, infra-operator.
