---
name: writing-for-agents
description: >-
  Write a document an agent consumes — a skill, an AGENTS.md, any file reached
  by a pointer — with sharp triggers, each piece on the right rung of the
  information hierarchy, and a completion criterion on every step. Use when
  creating or editing a skill, an AGENTS.md or any doc an agent loads.
source: >-
  distilled from mattpocock/skills/writing-for-agents (https://raw.githubusercontent.com/mattpocock/skills/main/skills/productivity/writing-for-agents/SKILL.md)
  sha256 551adca942227b44192edba88acd4e8db911f0121ce58ad16944ccf6a896a74a
  fetched 2026-09-25T17:00:11Z
---
# Writing for agents

Write a document an agent consumes — a skill, an `AGENTS.md`, a README, any
file reached by a pointer. The packaging differs; the writing does not: the
same levers make each one predictable, because the agent takes the same process
every run rather than producing the same output.

Use this skill when creating or editing a skill, an `AGENTS.md`, or any
document an agent loads. User-facing prose is the `writing` skill's job, not
this one.

## Context pointers

A **context pointer** is a reference held in the agent's context that names
out-of-context material and encodes the condition for reaching it. A skill's
description is one; a line in an `AGENTS.md` naming a doc is the same object.
The pointer's **wording**, not its target, decides when the agent reaches the
material and how reliably. A must-have target behind a weakly worded pointer is
a variance bug: sharpen the wording first, and inline the material only if
sharpening fails.

A pointer does two jobs: state what the material is, and list the **branches**
that should trigger reaching it.

- **Front-load the leading word.** The pointer is where it does its work.
- **One trigger per branch.** Synonyms renaming a single branch are one branch
  written twice; collapse them and keep only genuinely distinct branches.
- **Cut identity the body already carries.**

## The two loads

Every document and pointer you add spends one of two budgets:

- **Context load** is the cost of always-loaded material on the agent's
  window: an `AGENTS.md` line, a skill description, anything sitting in context
  every turn, spending tokens and attention whether or not it fires.
- **Cognitive load** is the cost on the human: which documents exist and when
  to reach for each. The human is the index. Not a cost to minimise: it is the
  price of human agency; spend it where human judgement matters, remove it
  where it does not.

Material reached only through a pointer escapes context load at the price of
the pointer's own line; material with no pointer at all rides entirely on
cognitive load.

## Information hierarchy

A document is built from two content types: **steps** (the ordered actions the
agent performs) and **reference** (definitions, rules, facts consulted on
demand). The core decision is where each piece sits on the ladder:

1. **In-file step** is the primary tier: what the agent does, in order.
2. **In-file reference** is consulted on demand. Often a legitimately flat
   peer-set, which is a fine arrangement, not a smell.
3. **Disclosed reference** is pushed into a separate file, reached by a
   context pointer, loaded only when the pointer fires.

**Progressive disclosure** is the move down the ladder — not primarily a token
optimisation but the way the hierarchy is protected. Branching is the cleanest
disclosure test: inline what every branch needs, and push behind a pointer what
only some branches reach.

**Co-location** decides what sits beside what once the rung is chosen: keep a
concept's definition, rules and caveats under one heading. Grouped material
reads as documentation written for the agent; scattered material does not.

**Sprawl** is the failure mode: a document simply too long, even when every
line is live. The cure is the ladder.

## Steps and completion criteria

Every step ends on a **completion criterion**, the condition that tells the
agent the work is done. Two properties make it a lever:

- **Clarity**: can the agent tell done from not-done? A vague bound invites
  **premature completion**. Sharpen the bound first — local and cheap.
- **Demand**: how much it requires. "Every modified model accounted for" forces
  thorough work where "produce a change list" does not.

The strongest criteria are both checkable and exhaustive.

## Leading words and negation

A **leading word** is a compact concept already in the model's pretraining that
the agent thinks with: _lesson_, _fog of war_, _tracer bullets_. Repeated as a
token, never as a sentence, it anchors a whole region of behaviour in the
fewest tokens by recruiting priors the model already holds. A coined word
recruits no priors: you pay in definition tokens what a pretrained word gives
free.

**Negation is the failure mode beside this lever.** Steering by prohibition
drags the forbidden behaviour into context and makes it more available, not
less. Prompt the **positive**: "write one-line comments" so the banned one is
never spoken. A prohibition earns its place only as a hard guardrail you cannot
phrase positively, and even then pair it with the target.

## Pruning

- **Single source of truth.** Duplication costs maintenance and tokens, and
  inflates a meaning's prominence past its real rank. A leading word repeats a
  token on purpose; duplication repeats a meaning by accident.
- **The environment is a source of truth too** — `package.json` scripts,
  config, directory layout, `--help`. A document restating it is a **cache**;
  cache the unwritten convention, the reason behind a choice, the gotcha no
  config confesses.
- **Relevance, line by line.** Without this discipline the default fate is
  **sediment**: stale layers that settle because adding feels safe and removing
  feels risky.
- **No-ops.** An instruction the model already obeys by default pays load to
  say nothing. The test is model-relative, not reader-relative. When a sentence
  fails, delete the sentence rather than trim words from it.

## Procedure

1. Name the document's reader and its one job before writing a line.
2. Write the pointer first: leading word, material, one trigger per branch.
3. Place every piece on the information hierarchy: steps in-file, reference
   in-file or disclosed behind a pointer.
4. End every step on a completion criterion that is checkable and exhaustive.
5. Prune: single source of truth, no no-ops, relevance line by line.

## Verification

The skill was followed correctly when:

- every always-loaded pointer states its material and its branches, front-loaded;
- every step ends on a completion criterion the agent can check;
- reference sits behind a pointer exactly when only some branches reach it;
- no line survives that the model already obeys by default.

## What this skill kept from upstream

Distilled from `mattpocock/skills/writing-for-agents`.

- **Context pointers and their wording.** The pointer, not the target, decides
  whether the material is reached; a weakly worded must-have is a variance bug.
- **The two loads.** Context load is spent every turn; cognitive load is the
  human's index. Both are budgets, and the split is the decision.
- **The information hierarchy and progressive disclosure.** Where each piece
  sits decides what every run carries.
- **Completion criteria on every step**, with clarity and demand as the two
  levers against premature completion.
- **Leading words and the negation failure mode.** Priors beat coined words;
  prompt the positive.
- **Pruning: single source of truth, caches, relevance, no-ops, sediment.**

## What was dropped, and why

- **`SKILL-MECHANICS.md` routing tables and the invocation-choice machinery.**
  This fleet has one orchestrator and no per-skill invocation flags; the
  description-as-trigger carries the routing.
- **The "when to split" taxonomy as prose.** Split by sequence or by invocation
  only when the cut earns one of the two loads; the ladder already says when.
- **Worked examples aimed at product docs.** The fleet's documents are
  operational (skills, AGENTS.md), and the `documentation` skill carries the
  WordPress-specific halves.

## What upstream was missing

- **House homes for the documents a skill produces.** This fleet records them
  in `.agents/docs/DISTILLATION.md` and the project's own notes, not upstream.
- **The fleet split between agent-facing and human-facing prose.** `writing`
  owns user-facing prose and the WordPress Documentation Style Guide;
  this skill owns what an agent reads.
- **Docblock truth.** The fleet's most common documentation defect is a
  docblock that disagrees with the code — WPCS checks shape, nothing checks
  truth. Upstream never met a WordPress codebase.
