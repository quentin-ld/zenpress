---
name: ai-block-integration
description: >-
  Does get AI-written content into WordPress blocks without an Attempt Block
  Recovery notice: convert markdown or HTML into blocks instead of pasting into
  post_content, edit block by block behind a content hash so hours of edits stay
  revertible, and prove the result with the project's structural, round-trip and
  hook gates. Use when a model is about to write a page, post, pattern or block
  markup, or when generated content must open cleanly in the block editor. Not
  for hand-written markup or non-WordPress output.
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

For **files** (patterns, templates, parts), ask the registry what the block
actually takes — `bin/harness blocks` dumps the installed catalog (names,
attribute types, supports, dynamic or not) to `.cache/blocks-catalog.json`,
because a block's schema is a fact of the installed WordPress and plugins,
not of a model's memory. Then write the block spec and let a function render
it — or write markup by hand against `gutenberg-content`'s grammar and
verify immediately:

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

The write path is served by the site itself, as abilities — the registry
speaks REST, WP-CLI 3 (`wp ability run`), and the MCP Adapter plugin, so any
client the agents run reaches the same contract:

- `harness/read-post-structure` — the outline, the content hash, the revision
  list: what an edit addresses, and the hash it must hold;
- `harness/read-post-markdown` — the content as Markdown: the token-cheap
  view for reasoning about what a post says, with the source's hash — read
  this before the raw string, and touch the raw string only to write;
- `harness/commit-write` — the contract write: `markup`, the `expected_hash`
  of your read, a fresh `operation_id`, and a `dry_run` flag that answers with
  the would-write report and touches nothing. A stale hash is refused, never
  forced; a landed operation replayed on unchanged content answers with its
  recorded result instead of a second revision; a commit verifies exactly one
  revision appeared and returns its id with the rollback target's;
- `harness/create-draft` — the creation half, and it is draft-first: a new
  post lands as a DRAFT pending human publication — the agent writes, the
  person publishes. `publish` is the explicit opt-out the replayable,
  journaled migrations pass (they run from a reviewed log, and their live
  result IS the record); a plain integration never passes it. A retried
  `operation_id` answers with the post it created, never a second one;
- `harness/restore-revision` — the rollback half, verified to belong to the
  post.

The write abilities are not public: they answer to an authenticated session
and check `edit_post` on the target's id — the exposure model is the
security model. If a project runs its own MCP server instead, call its
conversion or block-editing tool — not its raw-content tool.

### How an agent actually calls them

Three transports speak the registry, and which one answers depends on the
site's stack — check what `doctor` reports before choosing:

- **`wp ability run`** — needs WP-CLI 3 (`wp ability` is not registered on
  2.12, and the container's WP-CLI is DDEV's to upgrade, not the
  harness's);
- **the MCP Adapter plugin** — an owner decision, reported by `doctor`
  ("not active" means just that);
- **REST** — carries the public half only: the four public abilities list
  and run (`GET /wp-json/wp-abilities/v1/abilities/<name>/run`, an
  application password, no inputs); a private ability has no route and
  answers 404 there — the exposure model working, not a missing ability.

Where none of the three answers — the fleet's WP-CLI 2.12 containers
today — the transport that always works is `wp eval-file`, because the
abilities are plain registry calls and `wp_register_ability`'s registry
answers from PHP. One file, the whole round, run as:

```bash
bin/harness exec wp --user=1 eval-file /tmp/bridge-round.php
```

```php
<?php
// /tmp/bridge-round.php — the editing contract, as one round.
$run = static function ( string $name, array $input = array() ) {
	$ability = wp_get_ability( $name );
	return $ability->execute( $input ); // may return WP_Error
};

$post_id = 123;

$structure = $run( 'harness/read-post-structure', array( 'post_id' => $post_id ) );
$hash     = $structure['content_hash'];        // hold this: the write compares it

$markdown = $run( 'harness/read-post-markdown', array( 'post_id' => $post_id ) );
// read the markdown to reason; touch the raw string only to write

$dry = $run( 'harness/commit-write', array(
	'post_id'       => $post_id,
	'markup'        => '<!-- wp:paragraph --><p>New content.</p><!-- /wp:paragraph -->',
	'expected_hash' => $hash,
	'operation_id'  => 'change-123-v1',          // fresh every round
	'dry_run'       => true,
) );                                            // would_write: the report, nothing stored

$commit = $run( 'harness/commit-write', array(
	'post_id'       => $post_id,
	'markup'        => '<!-- wp:paragraph --><p>New content.</p><!-- /wp:paragraph -->',
	'expected_hash' => $hash,
	'operation_id'  => 'change-123-v1',
) );                                            // one revision, its id, the rollback target's

// A retried round with the same operation_id and the new hash answers
// `replayed => true`, never a second revision.

// Rollback: the commit named the revision to restore. A post's FIRST
// write has none (rollback_revision_id = 0 -- there was no pre-write
// state), so check before restoring, and check every call for WP_Error:
// an ability that answers WP_Error has not done the work.
if ( $commit['rollback_revision_id'] > 0 ) {
	$restore = $run( 'harness/restore-revision', array(
		'post_id'     => $post_id,
		'revision_id' => $commit['rollback_revision_id'],
	) );
	is_wp_error( $restore ) and print( $restore->get_error_message() );
}
```

`--user=1` is not a formality: without a user the permission callbacks
deny, which is the security model working.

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
bin/harness validate          # the editor's own save() comparison: the one gate that can say a block would open with a recovery notice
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

## Before the markup, after the write

The work has a bracket around it. Before any markup exists, `bin/harness
slice <mockup>` pre-cuts the design into the correspondence table
(`docs/design-slice.md`) — one row per section, one row per effect with the
`needs` column pre-filled — and the plan column is your work, never a
generated proposal. After the write, two on-demand reports close the other
end: `bin/harness visual` pairs screenshots against `.cache/visual/baseline/`
at 1440×900 and 390×844 (identical is the answer a matched template gives),
and `bin/harness perf` reports what the page actually delivers — html, inline
css against the ~40 KB line, script count. Both read `.config/site-urls.txt`,
the project-owned page list. On a store, both seed the cart fixture
(`.config/cart-fixture.json` + `WP_CART_PASSWORD` in `.config/wp-tests.env`,
`bin/harness cart-seed`) and carry its customer's minted session, because the
cart and checkout routes answer an empty-cart shell to a sessionless request;
a capture that forgets the shopper captures the wrong document.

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
