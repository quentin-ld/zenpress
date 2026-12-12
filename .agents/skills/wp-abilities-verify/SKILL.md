---
name: wp-abilities-verify
description: >-
  Verify Abilities API registrations: enumerate them, run the adversarial
  annotation check (a readonly ability that writes is a FAIL, not a warning),
  classify permission gates, and lint schemas. Use before an ability lands or
  as a health check on ones already shipped.
source: >-
  distilled from WordPress/agent-skills/wp-abilities-verify
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-abilities-verify/SKILL.md)
  sha256 0e5cb813998ea879bf7cde7f7d9e0163ee949062c7234a8aac52477569925cb6
  fetched 2026-12-12, no scan findings; the upstream carries an audit-doc
  cross-check (wp-abilities-audit) this fleet has no producer for yet, and
  the rules below are what survives contact with this fleet.
---

# Abilities verify

The centerpiece is the **adversarial annotation correctness check**: an
ability annotated `readonly: true` whose callback writes — a direct
`$wpdb->update`, `update_option`, a non-GET delegate, a cron schedule — is
a security and UX disaster, because agents plan actions on the basis of the
annotations they introspect. The check reads the callback body and compares
what it does against what the annotation claims.

## When to run it

After abilities are registered and before the change lands; as a health
check on shipped ones — a refactor that quietly turns a readonly ability
into a writing one is exactly the regression nobody notices. A checkout
with zero `wp_register_ability(` calls gets "nothing to verify", not an
empty PASS.

## The two modes

- **Static** — from the checkout, no environment: enumerate every
  `wp_register_ability(` call (the canonical formatting splits it across
  lines), run the adversarial check, classify the permission gates, lint
  the schemas.
- **Runtime** — with a live site: everything static does, plus
  authoritative enumeration (`wp_get_abilities()` — a source-only ability
  means the registration is not firing), execution with curated inputs,
  the anon/subscriber-denied admin-allowed permission roundtrip, and a
  twin-invocation heuristic on `idempotent: true`. A static PASS means "no
  obvious-shape violations", not "verified write-free".

## The checks

**Annotation correctness.** `readonly: true` → the callback writes
nothing: no database, options, post/user/term/comment data, filesystem,
cron, no non-GET HTTP. `destructive: false` → nothing deleted, refunded,
voided, trashed. `idempotent: true` → repeated calls have no additional
effect (core's definition), which static catches for counters and per-call
cron, runtime for visible state. False positives are suppressed with an
inline `// verify-ignore: <annotation> -- <reason>` comment, each one
justified — the suppression list is not a place patterns go to die.

**Permission gates.** The preferred shape is `current_user_can(...)`
against the target from the input. A literal `__return_true` is a
deliberate public read or a FAIL — the finding names which. `WP_REST_Request`
shapes and delegated-boolean patterns fail. Runtime adds the roundtrip:
anonymous and subscriber denied, the intended role allowed.

**Schema lints.** Object schemas declare `additionalProperties`; required
fields carry descriptions; enums are non-empty; no `$ref`; defaults are
statically constant; and an ability with required inputs is honest about
what it needs.

**Error vocabulary.** Every `WP_Error` code the callback can return belongs
to the ability's declared vocabulary; an undeclared code is a WARN — the
caller's switch statement is the contract nobody wrote down.

## The report

Every ability is OK, WARN or FAIL; a single FAIL fails the run, WARNs
without FAILs warn. Evidence per row: the claim, the result, the
file-and-line that proves it.

## Verification

The inventory matches the runtime registry; every annotation is true of the
body that runs under it; every gate answers the roundtrip; and the report
names the mode it ran in — a static PASS never presented as a verified
write-free one.
