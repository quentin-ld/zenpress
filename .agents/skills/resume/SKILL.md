---
name: resume
description: >-
  Does continue architect work from a task file after a rotation, crash or
  context loss, announcing the resumed task and picking up at the first
  unchecked item with code context rebuilt from the graft graph rather than chat
  history. Use when a session resumes an existing task file under .agents/tasks,
  or after any context reset in the middle of a cycle. Not for starting a new
  change (architect) or reviewing finished work (reviewer).
---

# Resume

Continue `/architect` work without chat history. **Use a worker-tier model.**

Follow the architect Phase 4–5 rules throughout (retry ceiling, self-review, thread rotation, completion message, implementation reflexes).

## Start

1. Read the task file in full — `## Session checkpoint` first
2. **Rebuild the code context from the graph, not from chat history.**
   `bin/harness graft ask "<the area this task touches>" --source` costs a few
   hundred tokens and returns exact `file:line` spans; reading the files it names
   to reconstruct that picture is the cost a rotation exists to avoid. Add
   `bin/harness graft callers <symbol> --depth 2` when the remaining tasks change
   a signature. The rule and the full command table are in the `graft` skill.
3. If the file does not exist or cannot be read, say: "Task file not found at `<path>`. Please provide the correct path or describe what we were working on."
4. Say: "Resuming from task N. Remaining: [list]. Next: [action]."
5. Execute from the first unchecked task (architect Phase 4–5 rules)

## Reference docs

Grep one section only — never load a whole `.agents/docs/` file. They run to megabytes and one section is almost always the answer.

## Plan changes

Update `## Tasks` and note in `## Log` if the remaining plan is wrong.

## Hand-off

Follow `review_required` and lint tiers from the task file and `AGENTS.md`.

## Project specifics

Paths, commands and build steps for this project are in `AGENTS.md` (and `workflow.md` when the project has one). Read them rather than assuming the layout of another project in this fleet.
