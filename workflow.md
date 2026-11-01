# ZenPress — workflow

The commands, setup and gates for this project. `AGENTS.md` is the agent's
delta; this file is the human reference and wins on a command.

## Prerequisites

DDEV. `bin/harness` resolves the backend, so `php`, `composer`, `node`, `npm`
and `wp` are never called directly.

## Setup once

```bash
composer install
npm install
bin/harness setup        # WordPress test library, where the project needs it
git config core.hooksPath .githooks
```

## Commands

| Command | When |
|---|---|
| `bin/harness doctor` | backend, tools, graft, manifest |
| `bin/harness lint` | WPCS + PHPStan |
| `bin/harness test` | unit suite |
| `bin/harness integration` | real WordPress, where the project has a suite |
| `bin/harness verify` | the pre-push gate |
| `npm run lint` / `npm run lint:css` | JS / SCSS |
| `npm run test:all` | end of a dev cycle |
| `npm run build` | production assets |
| `bin/harness pot` | i18n strings changed |
| `bin/harness zip` | distributable archive |
| `bin/harness package` | build + pot + zip |

`bin/harness help` lists the rest. The generated block below is the harness's
own description of its gates, and it wins where the two disagree.

## Code layout

`inc/core/` · `inc/classes/` · `inc/admin/` · `inc/settings/` · `inc/snippets/` ·
`assets/src/` → `assets/build/` · `languages/`

## License

GPL-2.0-or-later. See `LICENSE`.

<!-- harness:start -->
## Harness commands (0.1.0)

The canonical entry point is `bin/harness`. It resolves DDEV, then LocalWP,
then the host, so the same command works in every environment:

```bash
bin/harness doctor     # backend, tools, graft, manifest
bin/harness verify     # the pre-push gate
bin/harness pot        # pot + mo + json + php
bin/harness zip        # distributable archive
bin/harness package    # build + pot + zip
bin/harness help       # everything else
```

**Tests.** This project carries the harness's test layer: `bin/harness test` (unit), `bin/harness integration` (real WordPress, where the project has an integration suite), `bin/harness coverage`, `bin/harness test:js` (Vitest, where `tests/js/` exists), and `bin/harness e2e` (Playwright, where a config exists).

**Anti-tautology.** A test that cannot fail is worse than no test, because it still reports coverage. This is machine-enforced:

- `bin/harness mutation` runs Infection **on the diff only** (`--git-diff-lines`) and fails below **MSI 70**.
- `bin/harness counterfactual` substitutes one token on one changed line, runs the fastest suite that has tests, and reverts -- for the lines Infection cannot reach.
- `bin/check-test-antipatterns.php` runs on every commit. It is a tokenizer scan, not a style opinion, and it **blocks**: `assertTrue(true)` and friends on literals, `markTestSkipped()` with no reason, `expectException()` with no message, and any assertion inside a `try {} catch {}`.

A test that survives a mutation is a finding to fix, not a warning to note.

Enable the hooks once per clone:

```bash
git config core.hooksPath .githooks
```

The tables in this file describe what each gate runs; `bin/harness` is what
actually runs it. When the two disagree, `bin/harness` wins and this file is
wrong.
<!-- harness:end -->
