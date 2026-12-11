---
name: wp-block-development
description: >-
  Build or change a Gutenberg block in a plugin: block.json metadata, apiVersion 3,
  attributes and serialization, dynamic rendering, deprecations. Use when a block
  exists and the change is to its code, not to a page that uses it.
source: >-
  distilled from WordPress/agent-skills/wp-block-development
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-block-development/SKILL.md)
  sha256 d0db3166a84e2efeaa56a697f2b9879be96893bb8dc24f45438f444503699b36
  fetched 2026-12-11, no scan findings.
---

# Block development

A block is a contract with stored content. The `name` is permanent, the
attributes are the public API, and `save()` is the serializer: change it
without a deprecation and every existing post wearing that block opens with
"This block contains unexpected or invalid content".

## When to use

Use when the task is a block's own code: creating one, changing `block.json`,
fixing "attributes not saving", adding dynamic rendering, or adding a
migration. For a page or a pattern *using* blocks, read `gutenberg-content`;
for a theme's `theme.json`, templates and styles, read `wp-block-themes`.

## The three rules that decide most outcomes

1. **`apiVersion: 3`** in `block.json`. WordPress 6.9 enforces it in the schema
   and 7.0 runs the editor in an iframe; a lower version warns under
   `SCRIPT_DEBUG` and a style handle missing from `block.json` does not reach
   the iframe.
2. **Registration is server-side, from metadata.** `register_block_type(
   __DIR__ )` reads `block.json`; `wp_set_script_translations()` and
   conditional asset loading follow from it. Registering by hand duplicates the
   metadata and drifts from it.
3. **`save()` is a published format.** Add `deprecated` versions newest-first
   with their own `save` and an optional `migrate`; never edit an existing
   `deprecated` entry.

## Procedure

1. Locate the block before editing: `bin/harness graft ask "where is block
   <name> registered"` — the graph answers with `file:line` for a fraction of a
   read. Then `git grep -l '"name": "<namespace>/<block>"'` to find the
   `block.json`.
2. Change `block.json` and the server registration together. A new attribute
   needs its source decided: `attribute` (read from an HTML attribute of the
   selector), `rich-text` (read from the selector's inner HTML), or none
   (stored only in the block comment). Choosing wrong is the "attribute not
   saving" bug.
3. Implement the two sides consistently: `useBlockProps()` in `edit`,
   `useBlockProps.save()` in `save`, `get_block_wrapper_attributes()` in a
   dynamic `render`. A static block whose wrapper omits the block class is
   invalid.
4. Dynamic rendering: `render` in `block.json` (or `render_callback`), and keep
   `save()` `null` — a dynamic block is never validated against stored markup.
5. Build with what the project already declares: `npm run build` (`@wordpress/scripts`).
   Never add a second bundler, a bespoke webpack file, or a hand-written build
   script.
6. Verify: `bin/harness lint` and the project's suite; then insert the block in
   the editor, save, reload. A block that survives that round trip is done.

## Failure modes, and the first check for each

| symptom | first check |
|---|---|
| "Invalid block" after a change | `save()` output changed without a `deprecated` entry |
| Attribute silently lost | its source is `attribute`/`rich-text` and the HTML does not carry it |
| Style missing in the editor | the handle is not in `block.json`, or `apiVersion` < 3 |
| Block missing from the inserter | registration ran on a hook that had not fired, or `name` ≠ folder |

## Verification

The block inserts, saves and reloads without a validation notice; the front end
matches the editor; `bin/harness lint` is clean; and a post written *before*
the change still opens — that last one is the only real test of a migration.
