---
name: wp-patterns
description: >-
  Block patterns done right: the PHP registration headers, synced versus not,
  templateLock, dynamic content through Query Loop instead of runtime PHP, and
  the failure modes that put a pattern file next to a recovery notice. Use when
  writing or changing patterns/*.php.
source: >-
  distilled from WordPress/agent-skills/wp-patterns
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-patterns/SKILL.md)
  sha256 6874ebbb86b489230997e44647f9d767c6398640647fc50fcd70b6d5c57c45a8
  fetched 2026-12-12, no scan findings; the upstream's Playground bring-up is
  this fleet's DDEV, the gates are the project's own, and the rules below are
  what survives contact with this fleet.
---

# Block patterns

A pattern is a file under `patterns/*.php` whose header registers it and
whose body is static block markup. It is the fleet's most-written artifact,
and its two failure classes are both silent: markup that breaks the editor,
and a registration that looks right while the inserter disagrees.

## The header is the registration

```php
<?php
/**
 * Title: Hero — plants
 * Slug: theme-slug/hero-plants
 * Categories: featured
 * Inserter: yes
 * Block Types: core/template-part/header
 */
?>
```

- `Title`, `Slug` and `Categories` are the required three; a pattern
  missing one does not register, and the failure is "not in the inserter".
- The slug is namespaced — `theme-slug/pattern-name` — because slugs
  collide across theme and plugins, and a collision overwrites.
- `Inserter: no` hides it from the general inserter on purpose (a template
  pattern); confirm that is the intent, not a typo.
- Synced status is not a header: it comes from how the pattern is
  registered (`register_block_pattern` with the right flag) or from the
  editor. A file under `patterns/` is not synced by default.

## The four sync terms, and which one a composition ships as

Arbitrate by **who edits it and how often it changes** — the term is a
decision, not a habit:

| term | mechanism | who edits | use when |
|---|---|---|---|
| file + reference | `patterns/<name>.php`, placed by `wp:pattern {"slug"}` | code only; the editor sees a live reference, nothing editable | chrome-like composition, no per-instance fields, one commit updates every placement |
| file + overrides — **the default** | pattern file + inner `metadata.name` + `core/pattern-overrides` bindings; the placement carries its `overrides` | code for the base, named fields per placement in the editor | a repeated composition with per-placement text or media (hero, CTA, card) |
| `wp_block` synced | a `wp_block` post, placed by `core/block {"ref"}` | the site owner, in the editor, without a deploy | a composition the client owns editorially |
| copy | blocks pasted into `post_content` | whoever edits the page | a one-off editorial section |

Hard edges: the header and footer are template parts, never `wp_block`.
A component inside a query loop is **not** a `wp:pattern` reference —
`core/pattern` does not pass query context, so the loop item's dynamic
blocks lose their post (the product-rail lesson: a theme pattern may
`require` the card file instead). And a theme file referenced by slug is
seen by `markup`, `roundtrip` and `validate`; a `wp_block` post is not —
the file gates are the reason the default term is a file.

## Greenfield navigation: the links live in the part

When the mockup defines a nav and no legacy site exists, the header part
ships `wp:navigation-link` blocks written from the mockup — hardcoded
`href`/`label`, in the file, not a `wp_navigation` database fixture.
Chrome belongs to the files the gates see; a menu post is state a fresh
checkout cannot prove. In the editor the links stay blocks — editable,
detachable, or replaced by assigning a menu. A legacy site inverts the
row: its menu is the database's, and the part references it (peashup's
case, sync term `file + overrides`). Greenfield is the other row of the
same table, not a different method.

## The markup is static, the data is blocks

- Pattern content is block markup plus PHP string functions — no
  `get_posts()`, no `the_title()`, no runtime queries. Dynamic content is
  Query Loop: `core/query`, `core/post-template`, the post blocks inside,
  `core/query-no-results` for the empty case, pagination when the list
  needs it. Archive, search and category contexts come from the inherited
  query, never from hard-coded runtime PHP.
- Text is translatable and escaped from the first day: `esc_html__()`,
  `esc_html_e()`, `esc_url()` — with the theme's text domain, or the second
  language never loads.
- `viewportWidth` in the header makes the preview honest in the inserter;
  a hero previewed at 400px wide gets redesigned in the inserter.

## templateLock and the pattern contract

`templateLock` in a pattern's group markup controls what an editor may
restructure after inserting: `contentOnly` leaves the content editable and
the structure fixed, `all` freezes everything. Lock what the design
requires and nothing more — a fully locked pattern is a template wearing
a pattern's name.

**A pattern is copied on insert.** Changing the file does not retro-update
content already inserted from it, and changing block names or saved markup
in the pattern invites recovery prompts on every insert made before the
change. Treat a pattern edit as a schema edit: the inserter is the
integration test, and `bin/harness validate` is the gate that says whether
the blocks inside would open clean.

## Procedure

1. Find the pattern subject: `bin/harness graft grep` for an existing
   pattern, then read the file it names.
2. Write the header, then the markup against `gutenberg-content`'s grammar
   — one blank line between siblings, delimiters balanced, attributes as
   one JSON object, wrapper classes present.
3. Verify: `bin/harness markup patterns/<file>.php`, `bin/harness
   roundtrip`, `bin/harness validate` (the three gates every pattern
   passes), then the inserter check no script replaces: the pattern
   appears, inserts without a recovery notice, renders at desktop and
   mobile, and what `templateLock` locked resists editing.

## Failure modes

| symptom | first check |
|---|---|
| missing from the inserter | the required headers, the slug collision, `Inserter: no` |
| recovery notice on insert | delimiters, attribute JSON, wrapper classes — `bin/harness validate` names the block |
| stale or wrong dynamic content | runtime PHP in the body — Query Loop instead |
| styles do not match the theme | preset slugs that `theme.json` does not declare |
| translations do not load | the text domain on every string |
| pattern overwrote another | slug namespace |

## Verification

The pattern registers (inserter or `wp get_block_pattern`), the three
gates pass, the insert is clean at both widths, and the locked parts stay
locked — everything else is style.
