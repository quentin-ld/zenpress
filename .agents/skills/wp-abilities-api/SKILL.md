---
name: wp-abilities-api
description: >-
  Register WordPress abilities and ability categories, expose them over REST, and
  check their permissions. Use when a plugin must publish a capability for clients
  instead of hard-coding it into a chat UI or an MCP server.
source: >-
  distilled from WordPress/agent-skills/wp-abilities-api
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-abilities-api/SKILL.md)
  sha256 68152b5acc1b36b7d7aadd296363611db22bec1d23b556ec869744ef2bedfc5b
  fetched 2026-12-11, no scan findings.
---

# Abilities API

An **ability** is a named capability with an input and output schema, a
permission check and a callback. REST is one projection of it, not its
definition. Get that backwards and every new consumer — a command palette, an
MCP bridge, a chat panel — forces a re-registration.

## When to use

Use when a plugin must expose an operation to clients: registering abilities or
categories, debugging "the ability does not show up", or deciding whether
something should be an ability at all. Not for building an MCP server, and not
for a block's code.

## The rule that makes it work

**Register the domain capability, project it later.** The ability says what the
site can do and who may do it. `@wordpress/abilities`, the REST route, the
command palette and any MCP surface are projections that read the registry; they
carry no business rules of their own.

## Procedure

1. Find existing usage before adding any: `bin/harness graft ask "is there an
   ability registered for <capability>"`, then `git grep -n
   'wp_register_ability'`.
2. Confirm the API is present. WordPress 6.9 ships it in core; an older target
   needs the Abilities API plugin, and the project's WordPress floor decides
   which. Do not polyfill it in application code.
3. Register on the abilities hook, not on `init`:
   `wp_abilities_api_init` for abilities, `wp_abilities_api_categories_init`
   for categories. Registering earlier is the "does not show up" bug.
4. Write the declaration: a namespaced `name`, a `label` and `description` a
   human reads, `input_schema` and `output_schema` as JSON Schema,
   `permission_callback` and `execute_callback`.
5. Make the permission check a capability check, never a "is the user logged
   in" shortcut. An ability is a door: the lock belongs on it, not on the room
   behind it.
6. Return data, not HTML, and keep the callback deterministic — an ability is
   called by machines that retry.
7. Verify with WP-CLI before writing any client: the registry lists the
   ability, the REST route answers, and a request without the capability is
   refused.

## Failure modes

| symptom | first check |
|---|---|
| ability absent from the registry | registered before `wp_abilities_api_init`, or the plugin did not load |
| REST returns empty without error | the `permission_callback` answered false for that user |
| client sees a different shape | the schema is declared but the callback returns something else |
| category missing | registered on the abilities hook instead of the categories hook |

## Verification

The registry lists the ability and its category; a permitted request returns the
declared shape; a request without the capability is refused with a permission
error, not an empty body; and no client carries a business rule that belongs in
the callback.
