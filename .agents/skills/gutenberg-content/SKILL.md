---
name: gutenberg-content
description: >-
  Write block markup that opens cleanly: the serialization grammar, the rules that
  cause "Attempt Block Recovery", and the per-block traps. Use whenever block
  markup is typed by hand or by a model, in a pattern, a template or a page.
source: >-
  distilled from ross-mulcahy/gutenberg-block-authoring-skill/gutenberg-content
  upstream license: MIT (see the LICENSE file in the source repository)
  (https://raw.githubusercontent.com/ross-mulcahy/gutenberg-block-authoring-skill/main/gutenberg-content/SKILL.md)
  sha256 dc615ca9885074744d37e453b99035a2b73cc37e978dfa0df4ec65d1af1df04c
  fetched 2026-12-11, no scan failures; the upstream block reference (115 KB) is
  not vendored, the rules below are what survives contact with this fleet.
---

# Block content

The editor validates by running each block's `save()` and comparing it with the
stored markup. Anything that does not match opens with "This block contains
unexpected or invalid content". The grammar below is the whole defence.

## The grammar

```
<!-- wp:paragraph {"align":"center"} -->
<p class="has-text-align-center">Text.</p>
<!-- /wp:paragraph -->
```

- **Core blocks omit the namespace**: `<!-- wp:paragraph -->`, never
  `wp:core/paragraph`. A plugin block keeps its own: `wp:acme/widget`.
- **Attributes are one JSON object**: double quotes, no trailing comma, no
  comment, no single quotes. Omit the object entirely when every attribute is
  default — not `{}`.
- **Open and close names match exactly**; the closer is `<!-- /wp:name -->`.
- **A self-closing block** is `<!-- wp:name /-->` with no inner HTML: dynamic
  blocks (archives, latest-posts, search), `shortcode`, `pattern`,
  `template-part`.
- **The wrapper class is required** in saved markup: `wp-block-{name}` with the
  slash turned into a hyphen — `<figure class="wp-block-image">`. The editor
  adds it through `useBlockProps`; hand-written markup must write it, except
  the exceptions below.
- **Attributes and HTML must agree.** `wp:image` reads `url` from `<img src>`;
  a JSON `url` that the markup does not carry is a validation error.
- **No HTML comment that is not a delimiter.** Section labels, dividers and
  `<!-- TODO -->` break the editor. The only legitimate non-delimiter comments
  are `<!--more-->` inside `wp:more` and `<!--nextpage-->` inside `wp:nextpage`.
- **Glued means zero whitespace.** A parent's opening tag and its first
  child's delimiter comment share one line — `<div class="wp-block-group"><!-- wp:paragraph -->`
  — and the last child's closer shares the line of the parent's closing tag.
  A newline between them is the exact finding the markup gate names
  `parent-html-not-glued`; one blank line still separates siblings.

## The traps worth memorizing

| block | trap |
|---|---|
| `wp:paragraph` | its saved `<p>` carries no `wp-block-paragraph` class (the render adds one; the file must not) |
| `wp:heading` | `level` 2 is the default and must not be serialized; `<h2>` needs `class="wp-block-heading"` |
| `wp:image` | no `width`/`height` attributes on the `<img>` — dimensions come from the attachment id |
| `wp:button` | the `<a>` carries `wp-block-button__link wp-element-button`, and the conditional classes (`has-custom-font-size`, `has-border-color`) when those attributes are set |
| `wp:group` | `tagName` decides the element; the block class follows it (`wp-block-group`) |
| `wp:quote` | the text is a nested `wp:paragraph` inside the `<blockquote>` |
| `wp:list` | items are nested `wp:list-item` blocks, each its own delimiter pair |
| `wp:columns` / `wp:column` | a `wp:column` outside `wp:columns` is invalid nesting |
| any colour | `"style":{"color":{"text":"#123456"}}`, never a `typography.color` key |

## The workflow that never needs recovery

1. **Never type markup into a post if you can convert instead.** Write Markdown
   or HTML and convert server-side; a conversion is a function, a paste is a
   guess.
2. **Ask the registry, not the model.** `bin/harness blocks` dumps the
   installed block catalog — names, attribute types, supports, dynamic or not
   — to `.cache/blocks-catalog.json`. A block's schema is a fact of the
   installed WordPress and plugins, not of anyone's memory.
3. **Never paste a string into the editor.** Insert parsed block objects:
   `wp.blocks.rawHandler({ HTML })` then
   `wp.data.dispatch('core/block-editor').insertBlocks(blocks)` — the editor
   then owns serialization.
4. **Read before writing.** On an existing post, read the outline and the
   content hash, edit block by block, and refuse your own write if the hash
   moved.
5. **Gate the file, verify the content.** `bin/harness markup` scans
   `patterns/`, `templates/`, `parts/` and `styles/` for the structural rules;
   `bin/harness roundtrip` asks WordPress whether the content survives a parse
   and a re-serialize; `bin/harness validate` runs the editor's own save()
   comparison over every template and pattern — the one gate that can say a
   block would open with a recovery notice. Run all three after writing.
6. **Check one page in the editor before calling it done.** A block that saves
   and renders is the only evidence that counts.

## Verification

`bin/harness markup` clean; `bin/harness roundtrip` reports no drift;
`bin/harness validate` reports no invalid block; the block opens in the editor
without a recovery notice; and the front end shows what the preview showed.
