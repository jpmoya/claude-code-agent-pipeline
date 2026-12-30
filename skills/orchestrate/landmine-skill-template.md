# Landmine skill template

A landmine skill is a short note in an application repo that guards one rule a capable new engineer, or an agent, would get wrong without being told. `skill-touch.sh` reads these notes and tells the reviewer when a pull request changes the code one of them protects.

**When a rule earns a skill.** It passes at least one of these tests; otherwise leave it out:

- silent failure: nothing errors, the wrong thing just happens
- cross-system boundary: a shared database, a third-party system, a scheduler or a report reading our tables
- a money or data-loss rule
- two copies that must match: one rule hardcoded in more than one place
- an access chokepoint: one check that keeps the wrong people out

**Folder.** `.claude/skills/<name>/SKILL.md` in the application repo.

**Frontmatter.** Only `name` and `description`. The name is the folder name. The description is in the third person, says what the skill covers and when to use it, and names concrete triggers (tables, files, functions), in 300 characters or fewer. Too abstract and it never loads; too broad and it always does.

**Body.** 40 lines or fewer, one rule, the sections below in this order.

**Citations.** Point at code as `src/billing/total.ts` → `roundTotal`: a file plus a symbol. Never use line numbers, they are wrong after the next edit. Cite the file, not a whole directory: `skill-touch.sh` ignores a citation that covers more than 25 files.

**Trigger test.** Before merging a new skill, write three prompts that should load it and one near miss that should not, and record the result in the pull request.

## Skeleton

```
---
name: <folder-name>
description: Guards <what>. Use when <touching file X, function Y, table Z>.
---

# <Plain title>
## What this is                    (two or three lines, only what the code cannot tell you)
## The landmine                    (which kind; what breaks, who notices, how late)
## The rule (must always hold)     (one testable rule, using MUST)
## Before you touch it             (five concrete steps or fewer)
## How it is checked               (the test or CI job that catches it, or the check that is missing)
## Freshness
Source of truth: <generator, CI job or live command>
If they disagree: <which one wins>
```
