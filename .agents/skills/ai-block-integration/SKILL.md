---
name: ai-block-integration
description: >-
  Get AI-written content into WordPress without a repair notice: convert instead of
  pasting, edit block by block through a path that can be reverted, and prove the
  result with the project's own gates. Use whenever a model writes blocks, a
  pattern, or a page.
---

# AI block integration

The failure this skill prevents is the one that reaches the client's back office:
"This block contains unexpected or invalid content", and a human clicking
Attempt Block Recovery. It happens when markup is typed by a model instead of
produced by a function that the editor also runs.

Three rules, and the rest of this document is how to keep them.

1. **Convert, never paste.** Markdown or HTML in, blocks out, through a
   converter. A string pasted into `post_content` bypasses every check WordPress
   has.
2. **Edit block by block, with a hash.** Read the outline, hold its content
   hash, write, and refuse the write when the hash moved. Six hours of an
   assistant's edits must be revertible.
3. **Prove it with the gates.** The project carries them: a structural scan, a
   round-trip check, and the three git hooks. A page that passes all three and
   opens in the editor is done.

## When to use

Use when content is about to be written by a model into a page, a post or a
theme pattern; when a pattern must be generated; when an existing page must be
edited by an assistant. Not for a block's own code (`wp-block-development`), nor
for theme design values (`wp-block-themes`).

## Procedure

### 1. Decide the destination, then the shape

| destination | path |
|---|---|
| a theme section, shipped with the theme | a file in `patterns/`, generated once, committed |
| a page or post on a live site | block-by-block edit through the server, never a whole-content paste |
| a one-off import | convert to blocks, then insert, then re-read |

A pattern is a file and belongs in git. A page is content and belongs in the
database, with a revision per save.

### 2. Produce markup the way WordPress does

For **files** (patterns, templates, parts), write the block spec and let a
function render it — or write markup by hand against `gutenberg-content`'s
grammar and verify immediately:

```bash
bin/harness markup patterns/<name>.php     # structural rules, named findings
bin/harness roundtrip patterns/<name>.php  # parse -> re-serialize: any drift?
```

For **content**, the conversion is a function, and WordPress core has none:
there is no server-side Markdown to blocks API, `parse_blocks()` only tokenizes,
and re-serializing a string proves nothing about markup a model invented.

```bash
# 1. the model writes Markdown or HTML into a scratch file
# 2. the project's own converter, or the MCP server's block tool, turns it into
#    blocks -- a small PHP function that maps headings, paragraphs, lists,
#    quotes and images to block specs, then renders each spec
# 3. read the result back before it is stored
bin/harness roundtrip <post-id>
```

If the project has no converter, writing one is the task — not pasting markup.
`gutenberg-content` has the grammar it must emit, and the editor-side path
(`wp.blocks.rawHandler` then `insertBlocks`) is the same conversion where a
browser is available.

If the project runs an MCP server, call its conversion or block-editing tool —
`wp_alter_post`, `wp_edit_blocks`, or an equivalent — not its raw-content tool.

### 3. Write with a revertible path

- **Read first**: the outline (paths, types, hashes) is smaller than the
  content and is what an edit addresses.
- **Hold the hash**: content changed since your read means your edit is based on
  a page that no longer exists.
- **Dry run**: ask the tool for the post-edit outline before it saves.
- **One revision per save**: every write is a normal post update, so the
  revision is the undo.
- **Never write the whole content** to change one paragraph — `parse_blocks()`
  and `serialize_blocks()` re-encode what you did not intend to touch.

```bash
bin/harness roundtrip <post-id>            # after the write: did anything drift?
```

### 4. Verify, in this order

```bash
bin/harness markup            # the theme's files are structurally clean
bin/harness roundtrip         # the theme's files survive a parse and a re-serialize
bin/harness contrast          # WCAG AA per style variation, a report
bin/harness verify            # the project's own stage: lint, build, tests
```

Then the human-scale check no script replaces: open the page in the editor,
confirm no block shows a recovery notice, and compare the preview with the front
end.

### 5. Report what you did

Name the files or post IDs, the hash you held, the gates you ran and their exit
codes, and anything you chose not to change. An assistant that says "done"
without the gate output has not proven anything.

## The failure modes this prevents

| what a model does | what happens | the rule that prevents it |
|---|---|---|
| pastes Markdown into `post_content` | one Classic block, characters visible on the front end | convert instead |
| writes attributes as non-JSON | attributes dropped on the next write | `markup` rule `invalid-block-attributes` |
| writes a `className` that the markup does not carry | class silently missing, editor says invalid | `markup` rule `classname-not-reflected` |
| resends a whole post to change a sentence | re-encoding drift, invalid blocks | edit block by block |
| writes without reading | overwrites another author's change | hash check before write |
| leaves a `<!-- section -->` comment | block recovery | no comment that is not a delimiter |
| trusts `parse_blocks()` as a validator | it is a tokenizer and never fails | `markup` + `roundtrip` |

## Verification

The gates exit 0; `bin/harness roundtrip` reports no drift; the editor opens the
page with no recovery notice; and every write has a revision. Anything less is
an unfinished integration, not a stylistic preference.
