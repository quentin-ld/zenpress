---
name: wp-ability-development
description: >-
  Design a WordPress ability: the caller's task as the contract, small strict
  schemas, one predictable success shape, honest annotations, and permissions
  enforced during execution. Use when deciding what an ability accepts, returns,
  or does — including the ones a site registers for its agents.
source: >-
  distilled from WordPress/agent-skills/wp-ability-development
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-ability-development/SKILL.md)
  sha256 035e69633879f963b87f2ad57b61677fb2b6d274415d30b945fb4d5e841dfe55
  fetched 2026-12-12, no scan findings; the upstream's own pointers to
  wp-abilities-api carry the registration half, and the rules below are what
  survives contact with this fleet.
---

# Ability development

An ability is a contract first and a callback second. The callers are
machines: an agent plans from the name, the description and the schemas, and
everything the schemas did not say is a surprise on the caller's side of the
line. For registration and exposure, read `wp-abilities-api`; this is the
design half.

## Start from the caller's task

Name the request in the caller's words, then map those words to the
implementation. "Find published posts by this author" wants `status` and
`author` fields — the caller's vocabulary decides the field names, the
descriptions explain what each field controls, and the ability can be
chosen and formed from its front matter alone.

## The input is small and strict

- Ask for what the caller must supply; look up the rest. A product id and a
  quantity, not the price.
- `additionalProperties: false` on every object with a defined field set,
  nested objects included. A misspelled field that is rejected is a caller
  corrected; one that is ignored is a bug shipping.
- Every extra option is a combination to validate and support forever.
  Start strict; broaden for a real use case, never speculatively.
- Related fields become a nested object with its own schema — a name a
  caller can validate and pass around. An ability with distinct lookup
  forms models the choice inside the object (`selector` with `oneOf`), so
  the common inputs are defined once.

## One predictable success shape

A collection query returns a collection whether zero, one or many records
match, so the caller iterates in every case. A top-level shape that
alternates between a record and a list is a contract the caller has to
check before using. Same discipline for empty: an empty result and an error
are different answers, and conflating them makes the caller retry what
failed.

## Errors and CRUD stay consistent

- Error codes belong to one vocabulary, and the message carries the fact,
  not the internals. When a record's existence is sensitive, missing and
  inaccessible answer identically.
- A CRUD family shares shapes: what a create returns, an update accepts,
  and a read returns stay in agreement, or every consumer relearns the
  family member by member.

## Annotations describe execution, not intent

`readonly`, `destructive` and `idempotent` in `meta.annotations` are read
by agents to plan actions — they are claims about what happens during
execution, verified against the callback's body, not aspirations. An
`idempotent: true` that sends a notification every call is a lie with a
duplication incident attached.

## Permissions run during execution too

The permission callback is a preflight a caller can run without executing;
the execution path re-checks authorization before it reads protected data
or changes anything — the same rules, shared, both sides checked. Errors
from REST or MCP reach the caller: keep protected data out of the message,
and refuse rather than reveal.

## Verification

The schema answers a caller formed only from the front matter; the
callback's body matches every annotation; the permission is checked on the
execution path, not only at the gate; and `wp-abilities-verify` has read
the result before it ships.
