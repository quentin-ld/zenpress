---
name: wp-block-themes
description: >-
  Work on a block theme: theme.json settings versus styles, templates, parts,
  patterns, style variations, and why an edit looks ignored. Use when the theme is
  the subject, not a plugin's block code.
source: >-
  distilled from WordPress/agent-skills/wp-block-themes
  upstream license: GPL-2.0-or-later (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/WordPress/agent-skills/trunk/skills/wp-block-themes/SKILL.md)
  sha256 ae92ea0d67010c0e68a798dfd9ca8d196e66fa9602414bfa7fcca00dc1a95fa5
  fetched 2026-12-11, no scan findings.
---

# Block themes

A block theme is `theme.json` plus HTML. The HTML names blocks; `theme.json`
decides what those blocks may look like and what they look like by default.

## When to use

Use when the change is in `theme.json`, `templates/*.html`, `parts/*.html`,
`patterns/*.php` or `styles/*.json`; when a colour or font does not apply; when
the Site Editor and the front end disagree. For a block's own code, read
`wp-block-development`; for the markup inside a page, `gutenberg-content`.

## Settings are the UI, styles are the default

- **`settings`** decides what the editor offers: the palette, the type scale,
  spacing sizes, layout widths. A value not declared here is not offered, and a
  template that hard-codes it instead is a raw value the gate rejects.
- **`styles`** is the default appearance: element and per-block rules.
- **The cascade is core defaults → theme.json → child theme → user
  customizations.** "theme.json is ignored" is almost always the fourth layer:
  the user set a colour in the Site Editor, and that wins. Check Global Styles
  before editing the file.

## The house shape of a theme here

- Design values come from the project's token file and reach the page as
  **presets** (`var:preset|color|surface`) or `settings.custom` properties —
  never as a hex colour or a pixel size in a template or a pattern.
- Every generated pattern uses `__()` with the project's text domain from the
  first day, so a second language can be added later.
- Fonts are local, declared through `fontFace`; no remote resource.
- No JavaScript in the theme. If a requirement seems to need it, the
  requirement is wrong, not the theme.

## Procedure

1. Locate the subject before editing: `bin/harness graft ask "how does this
   theme style <element>"`, then read the file it names.
2. Change `theme.json` for settings, `styles/*.json` for a variation (each with
   a root `blockTypes`), `templates/*.html` and `parts/*.html` for structure,
   `patterns/*.php` for insertable sections.
3. Write markup by hand only against the grammar in `gutenberg-content`: one
   blank line between sibling blocks, a parent's HTML glued to its first child
   comment, no layout classes in saved markup, no `width` percentages.
4. Verify: `bin/harness markup` (structure), `bin/harness contrast` (WCAG AA per
   variation, a report), then `bin/harness roundtrip` for anything you wrote as
   content. `bin/harness markup` is the fast one and runs at commit anyway.
5. Look at it: a block theme's real test is the Site Editor and the front end
   agreeing. A template that renders but cannot be edited is not done.

## Bindings, locks, and per-block stylesheets

- **Block Bindings** connect a block attribute to a data source, and the
  sources are registered ones (`core/post-meta`, `core/pattern-overrides`,
  post and term data) — a `metadata.bindings` entry naming an unregistered
  source is markup the editor cannot honour. The binding is written in the
  block's attribute JSON, never as a hard-coded value beside it.
- **Pattern overrides** are the pattern's editable fields: the pattern's
  blocks carry `metadata.name`, the bound attributes declare
  `core/pattern-overrides`, and an insert from the pattern then exposes
  those fields without unfastening the structure. A pattern whose fields
  should vary per insert is a pattern plus overrides, not two patterns.
- **`templateLock`** belongs where structure must survive editing:
  `contentOnly` in a pattern or template part keeps the content editable
  and the tree fixed. Decide it per composition, and write the decision in
  the file — an unlocked hero is a decision too.
- **`wp_enqueue_block_style()`** ships a stylesheet only where its block
  appears, editor and front end alike; the `ver` is the cache story
  (filemtime of the file, or the theme version). This is how a zero-JS
  theme keeps its CSS honest: no global stylesheet carrying blocks a page
  never renders.

## Failure modes

| symptom | first check |
|---|---|
| a colour or font does not apply | the user's Global Styles override, then the preset slug |
| template not picked up | file name and location: `templates/page.html`, not a subfolder |
| part missing from the inserter | `parts/` must be flat, and the part must be referenced |
| pattern shows raw markup | no block delimiters, or Markdown — run `bin/harness markup` |
| style variation does nothing | its root `blockTypes`, and the block must be a variation-aware one |

## Verification

`bin/harness markup` clean; the template opens in the Site Editor and renders on
the front end; the variation applies; and no design value is typed in a
template.
