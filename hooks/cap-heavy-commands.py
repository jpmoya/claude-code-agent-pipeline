#!/usr/bin/env python3
"""PreToolUse(Bash) hook: run memory-heavy commands in their own systemd scope (Linux only).

On a small machine a runaway build or test run can exhaust memory, and the kernel then kills the biggest process, which may
be the agent session itself. This hook rewrites known heavy commands to
    systemd-run --user --scope -p MemoryMax=... -p CPUWeight=... -- bash -c '<command>'
so an out-of-memory kill is confined to that command. Everything else, and every machine without systemd-run, passes through.

Settings (environment): PIPELINE_HEAVY_MEM_MAX (default 2G), PIPELINE_HEAVY_CPU_WEIGHT (default 50; normal is 100).
If a legitimate build is killed (exit code 137), raise the memory limit.
"""
import json
import os
import re
import shlex
import shutil
import sys

MEM_MAX = os.environ.get("PIPELINE_HEAVY_MEM_MAX", "2G")
CPU_WEIGHT = os.environ.get("PIPELINE_HEAVY_CPU_WEIGHT", "50")

# JS build and test runners, and Python tests.
HEAVY = re.compile(
    r"(npm|pnpm|yarn|bun)( run)? (build|test)|next build|vitest|playwright|jest|pytest"
)


def passthrough():
    """Emit nothing => tool input is left unchanged."""
    sys.exit(0)


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        passthrough()

    tool_input = data.get("tool_input") or {}
    cmd = tool_input.get("command") or ""

    if not cmd:
        passthrough()
    if "systemd-run" in cmd:          # already wrapped, don't double-cap
        passthrough()
    if not HEAVY.search(cmd):         # not a heavy command, leave it alone
        passthrough()
    if not shutil.which("systemd-run"):   # capping unavailable: fail open
        passthrough()

    wrapped = (
        "systemd-run --user --scope --quiet --collect "
        f"-p {shlex.quote('MemoryMax=' + MEM_MAX)} -p {shlex.quote('CPUWeight=' + CPU_WEIGHT)} "
        f"-- bash -c {shlex.quote(cmd)}"
    )

    new_input = dict(tool_input)
    new_input["command"] = wrapped
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "updatedInput": new_input,
        }
    }))


if __name__ == "__main__":
    main()
