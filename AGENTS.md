# ZenPress — Agent Instructions

**Read `workflow.md` first.** It carries the setup, the commands, the gates and
the code layout; this file is the agent's delta and does not repeat them.

## Communication

Messages may arrive in French or English. **Always reply in US English.**
WordPress prose style: the fleet's style-guide mirror is in the workspace, not
this repository; look a section up rather than reading it whole.

**Reply verbosity:** conclusion first, then evidence. No preamble, no recap, no
closing remarks. Action over explanation. 1–4 lines unless the task needs more.
**Stop when done.**

## Project Facts

| | |
|---|---|
| Slug & text domain | `zenpress` |
| Bootstrap | `zenpress.php` → direct `require_once` calls |
| Version | `ZENPRESS_VERSION` in `inc/core/constants.php` |
| PHP / WP | 8.1+ (target 8.1–8.4) · 6.0+ |
| REST | `zenpress/v1` |
| Public hooks | `do_action('zenpress_caches_clear')` · `apply_filters('zenpress_disable_wp_rest_api_*')` |
| Storage | `zenpress_active_snippets` · `zenpress_admin_bar_enabled` (options) |
| Build & test | `workflow.md` |

## Workflow — Delegate, Don't Micromanage

You describe the outcome. The agent plans, implements, lints, logs, and fixes
from your test feedback. **You approve the plan once, then test.**

**Knowledge boundary:** never guess paths, APIs or commands. Verify with a tool
before claiming or acting, and say when a request exceeds the available context.

| Step | You | Agent |
|---|---|---|
| 1 | `/architect` + describe change | Clarify → plan → task file |
| 2 | "go" / adjust | Execute all tasks autonomously |
| 3 | Test in the site | Fix issues from your notes |
| 4 | Done testing | `/reviewer` if required |
| 5 | Release ready | `/release` after explicit version authorization |

## Model Tiers

Skills define **what**; the tier defines **how much capability** a thread needs.
Tier names are abstract — pick the model that matches.

| Tier | Use when | Typical skills |
|---|---|---|
| **Planning** | the answer is not in the task file | `/architect` 1–3 · low-risk `/reviewer` |
| **Worker** | the task file is the contract | `/architect` 4–5 · `/resume` · `/release` |
| **Audit** | judge only, no implementation | `/reviewer` when required · `/security` · `/qa` |

Planning until the plan is approved; worker after `go`; audit for `/security`
always and for `/reviewer` when `review_required: yes` or the risk includes
`rest`, `sql`, `auth`, `export` or `multisite`. Ambiguous SQL/auth/REST design
stops and re-runs planning on audit tier. Record the tier in note frontmatter as
`model_tier: planning | worker | audit`, never a vendor SKU.

## Token Economy

Every token costs.

- **Read:** grep first, read only the section you need, never re-read a file you
  just wrote. Parallelize independent reads and searches in one response.
- **Lint:** immediate after REST, SQL, auth, sanitization, PHP logic or JS;
  batch comments, docs and pure CSS up to five tasks; `npm run test:all` at the
  end. Say "Lint skipped per economy rules" when you skip.
- **Skip what did not change:** no `pot` without i18n changes, no `build`
  without `assets/src`, no `lint:css` without SCSS, no `verify:php` without PHP.
  The commands are in `workflow.md`.
- **Reference docs:** grep one `## Section`; never load a whole `.agents/docs/`
  mirror.

## Thread Rotation

Chat history is not memory; the task file is. Rotate to a new thread with
`/resume` after three worker tasks, about twenty turns, before a long break, or
when the context feels stale. Update `## Session checkpoint` first — last task,
files touched, open decisions, review required.

## Task File — External Memory

Path: `.agents/tasks/YYYY-MM-DD-<type>-<slug>.md`. Sections: `Goal` · `Context`
· `Tasks` · `Session checkpoint` · `Log` · `Feedback`. Frontmatter may carry
`review_required`, `risk` and `model_tier`. The agent creates and maintains it.
One task file per feature, plus one review note when required at
`.agents/notes/YYYY-MM-DD-review-<slug>.md`.

## Review — Required vs Optional

`/reviewer` is required when the change touches REST, Ajax or export flows; SQL,
custom tables, transients or option schema; capabilities, auth, multisite or
role checks; user input; or new interactive admin controls. It is optional for
comments and PHPDoc, pure SCSS, and copy inside i18n with no logic change. The
architect sets `review_required: yes` and re-evaluates after implementation.

## Hard Rules

**i18n** — never reword a string inside `__()`, `_e()`, `_n()`, `_x()`,
`esc_html__()` or `esc_attr__()`. Text domain stays `zenpress`. An intentional
string change is flagged in chat with a changelog entry and waits for
confirmation.

**Version** — never bump `ZENPRESS_VERSION`, headers, `Stable tag:` or package
versions without explicit owner authorization in the current conversation.

**Files** — never delete `.agents/tasks/` or `.agents/notes/` without owner
confirmation. Stay in task scope.

## Maintenance — Monthly Rule Review

Review this file and the skills monthly: are the rules still true, did an agent
repeat a mistake that needs one line, is anything dead, is the token size
creeping? Do not rewrite for style; change a rule only to fix observed behavior.

<!-- harness:start -->
## Harness runtime (0.1.0)

Every tool goes through `bin/harness`. It resolves the execution backend for
you, in this order: **DDEV**, then **LocalWP**, then the host.

```bash
bin/harness doctor          # backend, tools, graft, manifest — run this first
bin/harness env             # resolved paths
bin/harness help            # every command
```

**Never call `php`, `composer`, `node`, `npm` or `wp` directly.** The host has
neither Node nor PHP installed; a direct call fails in a way that looks like a
broken project rather than a broken environment.

| need | command |
|---|---|
| standards + static analysis | `bin/harness lint` |
| autofix | `bin/harness lint:fix` |
| code graph | `bin/harness graft ask "<question>" --source` |
| translations | `bin/harness pot` |
| distributable | `bin/harness zip` / `bin/harness package` |

**Tests.** This project carries the harness's test layer: `bin/harness test` (unit), `bin/harness integration` (real WordPress, where the project has an integration suite), `bin/harness coverage`, `bin/harness test:js` (Vitest, where `tests/js/` exists), and `bin/harness e2e` (Playwright, where a config exists).

**Anti-tautology.** A test that cannot fail is worse than no test, because it still reports coverage. This is machine-enforced:

- `bin/harness mutation` runs Infection **on the diff only** (`--git-diff-lines`) and fails below **MSI 70**.
- `bin/harness counterfactual` substitutes one token on one changed line, runs the fastest suite that has tests, and reverts -- for the lines Infection cannot reach.
- `bin/check-test-antipatterns.php` runs on every commit. It is a tokenizer scan, not a style opinion, and it **blocks**: `assertTrue(true)` and friends on literals, `markTestSkipped()` with no reason, `expectException()` with no message, and any assertion inside a `try {} catch {}`.

A test that survives a mutation is a finding to fix, not a warning to note.

The **code graph** is what you ask before you grep or open a file. `graft/` is a
local cache, not a commit: gitignored, regenerated by `bin/harness setup`, and
refreshed by every graft command before it answers, so what it returns already
describes the edits you have not committed. `bin/harness graft` runs in the
project's backend like every other tool.

```bash
bin/harness graft ask "<question>" --source   # understand or locate
bin/harness graft grep "<literal>"            # every occurrence
bin/harness graft callers <symbol> --depth 2  # what breaks if you touch it
```

When you used it, close your reply with the total it reports:
`🌱 graft saved ~12,400 tokens this turn (3 calls)`.

## Git hooks

Enable once per clone:

```bash
git config core.hooksPath .githooks
```

| stage | budget | contents |
|---|---|---|
| `pre-commit` | target < 10 s | staged-file lint, anti-pattern scan, unit tests when PHP changed |
| `pre-push` | target < 270 s | full lint, the suite, Infection and counterfactual on the diff |
| `pre-release` | unbounded | integration suite, Plugin Check, i18n, packaging |

The budgets are targets, not guarantees, and the hook prints what it actually
took. A suite that isolates every test in its own process costs roughly PHP
startup times the number of tests — a plugin here measures 38 s that way — and
the honest response is to move that suite to `pre-push`, never to lower the
number the gate claims.

Bypassing a hook with `--no-verify` is a hard rule violation, not a
convenience. If a gate is wrong, fix the gate and say so.

## Generated files

Most of this repository's tooling is **generated** and recorded in
`.harness/manifest.json`: `bin/`, `.config/`, `.githooks/`, `.agents/skills/`,
`.agents/docs/`, `composer.json`, `package.json`, `.gitignore`,
`.distignore` and this section. Editing one does not stick: `harness sync`
overwrites it. What the manifest does not own — your code, `readme.txt`, a seeded
file once it exists, and any text outside a marked region — is yours, and stays
as you leave it.
<!-- harness:end -->

<!-- graft:start -->
## Graft — repo context graph

This repo is indexed in `graft/`: small linked markdown nodes that explain each
system and carry exact file:line spans, kept in sync with the code through git.

For ANY task here — understanding how something works, finding where code lives,
or scoping a change — get context from the graph before grepping or opening
source files. Re-ask freely (it's cheap) and reuse literal identifiers you
already have (symbol, error string, file name) as the query. New to this repo?
Run `graft map` first — a token-budgeted orientation (dir clusters, hubs,
hotspots), no LLM, no key.

- Run `graft ask "<your question>" --source` → ranked nodes with the relevant
  code spans inlined (each hit's ≤8-line crux by default; `--full` for whole
  definitions when the crux isn't enough). Match the tool to the task shape:
  for understanding or editing, the top node IS the answer — cite its
  `covers:` file:line spans and edit straight from `--source`. For
  exhaustive tasks ("every occurrence / every caller of this pattern"), ranked
  results are top-N, not complete — run `graft grep "<literal>"` instead
  (exhaustive over indexed files, grouped by enclosing symbol), falling back
  to raw `grep -rn` only for unindexed files.
- `graft skeleton <file>` → every definition's signature + span, ~10× cheaper
  than reading the file; use it to skim an API surface.
- `graft callers <symbol>` gives precomputed, exact edges — who calls this.
  Add `--direction out` for what it calls, or `--depth N` to walk
  transitively for the full blast radius. For structural questions, skip
  ranking and use this directly.
- Or browse: `graft/INDEX.md` lists every node; follow the links.
- Monorepos and folders of multiple repos rank fairly across sub-projects —
  hits carry `[scope/]` labels naming which one they're from. Narrow with
  `graft ask "<task>" --in <scope>/` once you know where you're working.

If a returned span is truncated ("+N more lines"), open the file at that exact
range before finalizing. Only open source files when a node genuinely lacks a
needed detail, and then at the exact file:line the node points to — never
re-read whole files.

After big code changes, refresh the graph with `graft build` (deterministic,
no API key, $0).
<!-- graft:end -->
