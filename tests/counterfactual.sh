#!/usr/bin/env bash
# Counterfactual substitution check — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# Ported from the legacy harness `cmd_counterfactual` engine (wave W5.2, relay
# R1): one textual substitution on a changed line of the diff, run the project
# suite, revert. If the suite still passes, nothing it asserts depends on that
# line. Infection rewrites an AST node and knows the mutant is valid; this
# rewrites text and therefore checks. `php -l` runs after every substitution,
# and a mutation that does not parse is DISCARDED, never counted as a kill.
#
# Guardrails carried from the legacy (Q6):
#   - unambiguous pattern pairs only (`<` and `>` are absent on purpose: they
#     occur in `=>` and `->`, where a substitution would corrupt the file);
#   - the substitution lands in code, never inside a string literal or a
#     comment, and `<=` inside `<=>` (spaceship) is not substituted;
#   - changed lines come from `git diff -U0 --diff-filter=AM <base>` scoped to
#     the project's code paths;
#   - the suite is proven green BEFORE any substitution (a red suite would
#     make every substitution look like a kill);
#   - lock + journal + recovery in `.cache/`: recovery runs BEFORE anything
#     else after the lock, and before the diff is read (a leftover journal
#     means the tree is not what git thinks it is);
#   - revert is guaranteed on normal exit, refusal and catchable signals; the
#     journal covers SIGKILL;
#   - default cap 12, override `HARNESS_COUNTERFACTUAL_MAX`, and the cap is
#     NAMED in the report when reached;
#   - 0 substitution executed is the named verdict VACUOUS and a non-green
#     exit (fail-closed): a suite that passes on 0 substitution proves nothing.
#
# Diff base (Q7, shared contract with the `mutation` command, R3):
# `mutation_base` returns the ref the diff is judged against:
#   - `HARNESS_MUTATION_BASE` when set;
#   - otherwise the current branch's `@{upstream}` ("what the push sends");
#   - otherwise HEAD, with a named warning (no upstream);
#   - an unresolvable ref falls back to HEAD with a named warning.
# `counterfactual_patterns` and `counterfactual_find` are also part of that
# shared contract. The script runs its entrypoint only when executed directly,
# so a sibling payload may source it for these functions.
#
# Contract difference with `check` (ADR 0007): `check` is read-only and never
# mutates the checkout. This script performs a BOUNDED TEMPORARY WRITE: the
# changed line is replaced, the suite runs, and the original bytes are put
# back. `.cache/` is the only other write (lock, journal, verdict, replay
# cache).
#
# PASS-verdict replay cache (wave W5.2 R2, owner decision Q3):
#   - content-addressed PASS verdicts live in `.cache/gate-results/<sha256>`;
#     the legacy `.cache/gate-results/` root and the named invalidation command
#     `rm -rf .cache/gate-results` are kept;
#   - the sha256 key covers the frozen list: gate name, tool version LINE
#     (empty = tool absent = never replay), factory commit, runtime bytes
#     (`tests/counterfactual.sh`), coverage driver, PHP version, sorted loaded
#     extensions, PHPUnit version LINE, config bytes, sources tree, tests tree,
#     diff base, changed lines, factory tree state sha256 (HEAD + sorted status
#     porcelain; a dirty factory worktree changes the key and forces a real
#     run);
#   - ONLY an uncapped PASS is stored. SURVIVED, VACUOUS, refusals, errors and
#     cap-limited passes are never stored and run for real next time;
#   - a replay prints "replayed, not run", the named invalidation command and
#     the stored verdict; replay is never silent and skips the suite entirely;
#   - the key cannot name what is not in the tree (a flaky test, a shared
#     resource, a machine under load): the invalidation command is the answer;
#   - replay requires `HARNESS_FACTORY_COMMIT` and `HARNESS_FACTORY_TREE_SHA256`
#     (both forwarded by the host launcher) and non-empty tool/PHPUnit version
#     lines. Without them replay is disabled (real run) with a named warning;
#   - `.cache/counterfactual-verdict` stays the last-invocation summary and
#     carries a second `source=real|replayed` line when replay is enabled so
#     doctor/status can distinguish a real run from a replay.
#
# Exit codes: 0 all checked substitutions killed (or a stored PASS replayed);
# 1 survivors or VACUOUS (non-green); 2 refusal (no test layer, no PHPUnit
# config with tests, DDEV guard, red baseline suite, invalid cap, lock timeout).
#
# Usage (inside the project DDEV container, from the project root):
#   bash tests/counterfactual.sh
# Environment:
#   HARNESS_FACTORY_COMMIT            factory commit bound into the replay key
#   HARNESS_FACTORY_TREE_SHA256       factory tree state (HEAD + sorted status
#                                    porcelain) bound into the replay key; dirty
#                                    factory worktree = different key = real run
#   HARNESS_MUTATION_BASE             diff base override (default @{upstream})
#   HARNESS_COUNTERFACTUAL_MAX        cap of checked substitutions (default 12)
#   HARNESS_COUNTERFACTUAL_LOCK_WAIT  seconds to wait for a concurrent run (300)
set -euo pipefail
export LC_ALL=C

COUNTERFACTUAL_JOURNAL_REL=".cache/counterfactual-journal"
COUNTERFACTUAL_LOCK_REL=".cache/counterfactual-lock"
COUNTERFACTUAL_VERDICT_REL=".cache/counterfactual-verdict"
COUNTERFACTUAL_REPLAY_ROOT=".cache/gate-results"
COUNTERFACTUAL_REPLAY_INVALIDATION="rm -rf .cache/gate-results"
COUNTERFACTUAL_TOOL_VERSION="wp-harness-counterfactual/1"
COUNTERFACTUAL_MAX_DEFAULT=12
COUNTERFACTUAL_LOCK_WAIT="${HARNESS_COUNTERFACTUAL_LOCK_WAIT:-300}"

info() {
    printf '%s\n' "$*"
}

warn() {
    printf '%s\n' "$*" >&2
}

refuse() {
    printf 'Error: %s\n' "$*" >&2
    exit 2
}

step() {
    printf '\n==> %s\n' "$*"
}

# Unambiguous substitution pairs, in the legacy order. Bare `<` and `>` are
# absent on purpose: they also occur in `=>` and `->` and a substitution there
# corrupts the file instead of changing its meaning.
counterfactual_patterns() {
    cat <<'EOF'
===
!==
!==
===
&&
||
||
&&
>=
>
<=
<
true
false
false
true
(int)
(string)
(bool)
(int)
(string)
(int)
min(
max(
max(
min(
strtolower(
strtoupper(
strtoupper(
strtolower(
array_values(
array_filter(
EOF
}

# Where, on this line, the pattern first occurs in code: not inside a string
# literal and not inside a comment. Prints the 0-based offset, or nothing when
# the token only appears inside a string or a comment. A backslash escapes the
# next character as it does in PHP. `<=` inside `<=>` is the spaceship operator,
# not a comparison, so it is skipped.
counterfactual_find() {
    local line="$1" pattern="$2"
    local n=${#line} lp=${#pattern} i=0 ch j k
    while (( i < n )); do
        ch="${line:i:1}"
        if [[ "$ch" == "\\" ]]; then
            i=$(( i + 2 ))
            continue
        fi
        if [[ "$ch" == "'" || "$ch" == '"' ]]; then
            j=$(( i + 1 ))
            while (( j < n )); do
                k="${line:j:1}"
                if [[ "$k" == "\\" ]]; then
                    j=$(( j + 2 ))
                    continue
                fi
                if [[ "$k" == "$ch" ]]; then
                    break
                fi
                j=$(( j + 1 ))
            done
            if (( j < n )); then
                i=$(( j + 1 ))
            else
                i=$n
            fi
            continue
        fi
        if [[ "$ch" == "/" ]]; then
            k="${line:i+1:1}"
            if [[ "$k" == "/" ]]; then
                break
            fi
            if [[ "$k" == "*" ]]; then
                j="${line:i+2}"
                k="$j"
                j="${j%%\*/*}"
                if [[ "$j" == "$k" ]]; then
                    i=$n
                    continue
                fi
                i=$(( i + 2 + ${#j} + 2 ))
                continue
            fi
        fi
        if [[ "${line:i:lp}" == "$pattern" ]]; then
            if [[ "$pattern" == "<=" && "${line:i+lp:1}" == ">" ]]; then
                i=$(( i + 1 ))
                continue
            fi
            printf '%s' "$i"
            return 0
        fi
        i=$(( i + 1 ))
    done
    return 1
}

# Diff base shared contract (Q7): `@{upstream}` means "what the push would
# send"; HARNESS_MUTATION_BASE overrides it; no upstream or an unresolvable ref
# falls back to HEAD with a named warning. Never uses `origin/HEAD` (measured
# legacy disaster: the whole migration diff instead of the edit).
mutation_base() {
    local base="${HARNESS_MUTATION_BASE:-}"
    if [[ -z "$base" ]]; then
        if ! base="$(git rev-parse --abbrev-ref --symbolic-full-name @{upstream} 2>/dev/null)"; then
            base=""
        fi
        base="${base//[[:space:]]/}"
    fi
    if [[ -z "$base" ]]; then
        warn "warning: this branch has no upstream, so the check judges the working tree (HEAD). Point it at one (git branch --set-upstream-to=origin/<branch>) to judge the push, or set HARNESS_MUTATION_BASE to judge something else. Falling back to HEAD."
        base="HEAD"
    fi
    if ! git rev-parse --verify --quiet "${base}" >/dev/null 2>&1; then
        warn "warning: git ref '${base}' does not resolve here — falling back to HEAD"
        base="HEAD"
    fi
    printf '%s' "$base"
}

# The code paths the diff is scoped to: root-level PHP files plus top-level
# source directories that contain PHP, never dev/private/harness directories.
counterfactual_code_paths() {
    local paths=() file dir
    for file in "$ROOT"/*.php; do
        if [[ -f "$file" ]]; then
            paths+=("$(basename "$file")")
        fi
    done
    for dir in "$ROOT"/*/; do
        if [[ ! -d "$dir" ]]; then
            continue
        fi
        dir="${dir%/}"
        dir="${dir##*/}"
        case "$dir" in
            .*|tests|fixtures|vendor|node_modules|build|dist|artifacts|test-results|languages)
                continue
                ;;
        esac
        if [[ -n "$(find "$ROOT/$dir" -name '*.php' -type f -print -quit)" ]]; then
            paths+=("$dir")
        fi
    done
    if [[ ${#paths[@]} -eq 0 ]]; then
        paths=(".")
    fi
    printf '%s\n' "${paths[@]}"
}

# The test directories a PHPUnit config declares, resolved relative to that
# config's own directory (legacy `_suite_dirs`).
counterfactual_suite_dirs() {
    local config="$1" config_dir dir
    config_dir="$(dirname "$config")"
    while IFS= read -r dir; do
        if [[ -z "$dir" ]]; then
            continue
        fi
        printf '%s\n' "${config_dir}/${dir}"
    done < <(sed -n 's:.*<directory[^>]*>\([^<]*\)</directory>.*:\1:p' "$ROOT/$config" 2>/dev/null)
}

# The PHPUnit config whose declared directories actually contain tests (legacy
# `_config_with_tests`): not "the first config that exists".
counterfactual_config_with_tests() {
    local candidate dir count total
    for candidate in "$@"; do
        if [[ ! -f "$ROOT/$candidate" || -L "$ROOT/$candidate" ]]; then
            continue
        fi
        total=0
        while IFS= read -r dir; do
            if [[ -z "$dir" ]]; then
                continue
            fi
            count=0
            if [[ -d "$ROOT/$dir" && ! -L "$ROOT/$dir" ]]; then
                count="$(find "$ROOT/$dir" -name '*Test.php' -type f | wc -l | tr -d '[:space:]')"
            fi
            total=$(( total + count ))
        done < <(counterfactual_suite_dirs "$candidate")
        if [[ "$total" -gt 0 ]]; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

# Legacy `_tests_config` candidate order.
counterfactual_tests_config() {
    counterfactual_config_with_tests \
        .config/phpunit.xml.dist .config/phpunit.xml \
        .config/phpunit.integration.xml.dist .config/phpunit.integration.xml \
        phpunit.xml.dist phpunit.xml
}

counterfactual_test_layer_present() {
    local file
    for file in "$ROOT"/*.php; do
        if [[ -f "$file" ]] && grep -qiE '^[[:space:]/#*@]*Plugin Name[[:space:]]*:' "$file"; then
            return 0
        fi
    done
    return 1
}

# Run the project suite for the derived config; output is suppressed like the
# legacy substitution runs, only the exit status matters.
counterfactual_suite_run() {
    local config="$1"
    if [[ "$config" == *integration* ]]; then
        if [[ ! -f "$ROOT/.config/wp-tests.env" ]]; then
            refuse "no WordPress test stack configured (.config/wp-tests.env missing) for integration config ${config}"
        fi
        (
            set -a
            # shellcheck disable=SC1091
            . "./.config/wp-tests.env"
            set +a
            export WP_TESTS_DIR="$PWD/${WP_TESTS_DIR:-}" \
                   WP_CORE_DIR="$PWD/${WP_CORE_DIR:-}" \
                   TMPDIR="$PWD/${TMPDIR:-}"
            php vendor/bin/phpunit --configuration="$config" --no-coverage
        ) </dev/null >/dev/null 2>&1
    else
        php vendor/bin/phpunit --configuration="$config" --no-coverage \
            </dev/null >/dev/null 2>&1
    fi
}

counterfactual_tool_version() {
    printf '%s' "$COUNTERFACTUAL_TOOL_VERSION"
}

counterfactual_file_sha256() {
    sha256sum "$1" | cut -d' ' -f1
}

counterfactual_php_version() {
    local value=""
    if value="$(php -r 'echo PHP_VERSION;' 2>/dev/null)"; then
        :
    else
        value=""
    fi
    printf '%s' "$value"
}

counterfactual_php_extensions_sha256() {
    local extensions=""
    if extensions="$(php -r 'echo implode("\n", get_loaded_extensions());' 2>/dev/null)"; then
        :
    else
        extensions=""
    fi
    if [[ -z "$extensions" ]]; then
        printf '' | sha256sum | cut -d' ' -f1
    else
        printf '%s\n' "$extensions" | LC_ALL=C sort -u | sha256sum | cut -d' ' -f1
    fi
}

counterfactual_coverage_driver() {
    local modules="" ondemand=""
    if modules="$(php -m 2>/dev/null)"; then
        :
    else
        modules=""
    fi
    if printf '%s\n' "$modules" | grep -iqx pcov; then
        printf 'pcov'
        return 0
    fi
    if printf '%s\n' "$modules" | grep -iqx xdebug; then
        printf 'xdebug'
        return 0
    fi
    if ondemand="$(php -d zend_extension=xdebug.so -m 2>/dev/null)"; then
        :
    else
        ondemand=""
    fi
    if printf '%s\n' "$ondemand" | grep -iqx xdebug; then
        printf 'xdebug-on-demand'
        return 0
    fi
    printf 'none'
}

counterfactual_phpunit_version() {
    local output="" first=""
    if output="$(php vendor/bin/phpunit --version 2>&1)"; then
        :
    else
        output=""
    fi
    first="${output%%$'\n'*}"
    first="${first//$'\r'/}"
    printf '%s' "$first"
}

counterfactual_sources_sha256() {
    local scope_paths=() path
    while IFS= read -r path; do
        if [[ -n "$path" ]]; then
            scope_paths+=("$path")
        fi
    done < <(counterfactual_code_paths)
    (
        cd "$ROOT"
        find "${scope_paths[@]}" -type f -name '*.php' | LC_ALL=C sort -u \
            | while IFS= read -r file; do
                printf '%s\t%s\n' "${file#./}" "$(sha256sum "$file" | cut -d' ' -f1)"
            done
    ) | sha256sum | cut -d' ' -f1
}

counterfactual_tests_sha256() {
    (
        cd "$ROOT"
        if [[ -d tests ]]; then
            find tests -type f -name '*.php' | LC_ALL=C sort -u \
                | while IFS= read -r file; do
                    printf '%s\t%s\n' "$file" "$(sha256sum "$file" | cut -d' ' -f1)"
                done
        fi
    ) | sha256sum | cut -d' ' -f1
}

# Frozen sha256 replay key: one `<field>=<value>` line per entry in the fixed
# order documented in factory/replay.py and docs/workflows.md.
counterfactual_replay_key() {
    local tool_version="$1" factory_commit="$2" runtime_sha256="$3"
    local coverage_driver="$4" php_version="$5" php_extensions_sha256="$6"
    local phpunit_version="$7" config_sha256="$8" sources_sha256="$9"
    local tests_sha256="${10}" diff_base="${11}" changed_lines_sha256="${12}"
    local factory_tree_sha256="${13}"
    {
        printf 'gate=%s\n' "counterfactual"
        printf 'tool_version=%s\n' "$tool_version"
        printf 'factory_commit=%s\n' "$factory_commit"
        printf 'runtime_sha256=%s\n' "$runtime_sha256"
        printf 'coverage_driver=%s\n' "$coverage_driver"
        printf 'php_version=%s\n' "$php_version"
        printf 'php_extensions_sha256=%s\n' "$php_extensions_sha256"
        printf 'phpunit_version=%s\n' "$phpunit_version"
        printf 'config_sha256=%s\n' "$config_sha256"
        printf 'sources_sha256=%s\n' "$sources_sha256"
        printf 'tests_sha256=%s\n' "$tests_sha256"
        printf 'diff_base=%s\n' "$diff_base"
        printf 'changed_lines_sha256=%s\n' "$changed_lines_sha256"
        printf 'factory_tree_sha256=%s\n' "$factory_tree_sha256"
    } | sha256sum | cut -d' ' -f1
}

counterfactual_read_replay_cache() {
    local key="$1"
    local file="$ROOT/$COUNTERFACTUAL_REPLAY_ROOT/$key"
    local gate="" record_key="" verdict="" checked="" killed=""
    local survived="" skipped="" cap="" line
    if [[ ! -f "$file" || -L "$file" ]]; then
        return 1
    fi
    while IFS= read -r line; do
        case "$line" in
            gate=*) gate="${line#gate=}" ;;
            key=*) record_key="${line#key=}" ;;
            verdict=*) verdict="${line#verdict=}" ;;
            checked=*) checked="${line#checked=}" ;;
            killed=*) killed="${line#killed=}" ;;
            survived=*) survived="${line#survived=}" ;;
            skipped=*) skipped="${line#skipped=}" ;;
            cap=*) cap="${line#cap=}" ;;
            *) return 1 ;;
        esac
    done < "$file"
    if [[ "$gate" != "counterfactual" || "$record_key" != "$key" || "$verdict" != "PASS" ]]; then
        return 1
    fi
    if [[ ! "$checked" =~ ^[1-9][0-9]*$ || ! "$killed" =~ ^[0-9]+$ || "$survived" != "0" || ! "$skipped" =~ ^[0-9]+$ || "$cap" != "no" ]]; then
        return 1
    fi
    printf '%s|%s|%s|%s|%s|%s\n' "$verdict" "$checked" "$killed" "$survived" "$skipped" "$cap"
}

counterfactual_store_replay_cache() {
    local key="$1" checked="$2" killed="$3" skipped="$4" dir tmp
    dir="$ROOT/$COUNTERFACTUAL_REPLAY_ROOT"
    if [[ -L "$ROOT/.cache" || -L "$dir" ]]; then
        refuse ".cache and .cache/gate-results must not be symbolic links"
    fi
    if [[ -e "$dir" && ! -d "$dir" ]]; then
        refuse ".cache/gate-results is not a directory"
    fi
    mkdir -p "$dir"
    tmp="$dir/.tmp.$$"
    printf 'gate=counterfactual\nkey=%s\nverdict=PASS\nchecked=%s\nkilled=%s\nsurvived=0\nskipped=%s\ncap=no\n' \
        "$key" "$checked" "$killed" "$skipped" > "$tmp"
    mv -f "$tmp" "$dir/$key"
}

counterfactual_lock() {
    local dir owner waited=0
    dir="$ROOT/$COUNTERFACTUAL_LOCK_REL"
    if [[ -L "$ROOT/.cache" || -L "$dir" ]]; then
        refuse ".cache and .cache/counterfactual-lock must not be symbolic links"
    fi
    mkdir -p "$ROOT/.cache"
    while ! mkdir "$dir" 2>/dev/null; do
        owner=""
        if [[ -f "$dir/pid" ]]; then
            if owner="$(cat "$dir/pid" 2>/dev/null)"; then :; else owner=""; fi
            owner="${owner//[[:space:]]/}"
        fi
        if [[ -n "$owner" ]] && kill -0 "$owner" 2>/dev/null; then
            if [[ "$waited" -eq 0 ]]; then
                warn "warning: another counterfactual run is in progress in this project (pid ${owner}). Waiting for it: two runs in one project substitute the same lines into each other's pre-images, and neither verdict is about the tree it thinks it read."
            fi
            if [[ "$waited" -ge "$COUNTERFACTUAL_LOCK_WAIT" ]]; then
                refuse "another counterfactual run (pid ${owner}) still holds ${COUNTERFACTUAL_LOCK_REL} after ${COUNTERFACTUAL_LOCK_WAIT}s. Wait for it, stop it, or — if pid ${owner} is not a counterfactual run — remove ${COUNTERFACTUAL_LOCK_REL} yourself."
            fi
            sleep 1
            waited=$(( waited + 1 ))
            continue
        fi
        if [[ -z "$owner" && "$waited" -lt 5 ]]; then
            # An empty pid file is the instant between the mkdir that won the
            # lock and the write that names the winner; stealing a live run's
            # lock is worse than waiting a second.
            sleep 1
            waited=$(( waited + 1 ))
            continue
        fi
        rm -rf "$dir"
    done
    printf '%s\n' "$$" > "$dir/pid"
    COUNTERFACTUAL_LOCK_HELD=1
}

counterfactual_unlock() {
    if [[ "${COUNTERFACTUAL_LOCK_HELD:-0}" != "1" ]]; then
        return 0
    fi
    rm -rf "$ROOT/$COUNTERFACTUAL_LOCK_REL"
    COUNTERFACTUAL_LOCK_HELD=0
}

counterfactual_journal_path() {
    printf '%s/%s' "$ROOT" "$COUNTERFACTUAL_JOURNAL_REL"
}

# $1 file (relative to the project), $2 line, $3 substituted, $4 pre-image.
counterfactual_journal_write() {
    local path tmp
    path="$(counterfactual_journal_path)"
    mkdir -p "$(dirname "$path")"
    tmp="${path}.$$"
    printf '%s\n%s\n%s\n%s\n' "$1" "$2" "$3" "$4" > "$tmp"
    mv -f "$tmp" "$path"
}

counterfactual_journal_clear() {
    rm -f "$(counterfactual_journal_path)"
}

# Escape the three characters sed reserves in a replacement: backslash, & and
# the | delimiter.
counterfactual_sed_replacement() {
    local out="$1"
    out="${out//\\/\\\\}"
    out="${out//&/\\&}"
    out="${out//|/\\|}"
    printf '%s' "$out"
}

# Replace one whole line in place. GNU sed preserves a missing final newline
# (proven by the revert/recover tests with and without a trailing newline).
counterfactual_replace_line() {
    local path="$1" line="$2" replacement="$3" escaped
    escaped="$(counterfactual_sed_replacement "$replacement")"
    sed -i "${line}s|.*|${escaped}|" "$path"
}

# Put the tree back the way a killed run found it — and say so. Runs after the
# lock and BEFORE the diff is read: a leftover journal means the tree is not
# what git thinks it is. Every path reports; undecidable cases leave the file
# alone rather than guessing.
counterfactual_recover() {
    local path file="" line="" mutated="" original="" current hits count found
    path="$ROOT/$COUNTERFACTUAL_JOURNAL_REL"
    if [[ ! -f "$path" || -L "$path" ]]; then
        return 0
    fi
    if ! { IFS= read -r file && IFS= read -r line && IFS= read -r mutated && IFS= read -r original; } < "$path"; then
        warn "warning: a counterfactual journal is present but unreadable: ${COUNTERFACTUAL_JOURNAL_REL}"
        warn "It names no pre-image, so nothing was restored. Remove it once the tree is known good: rm -f ${COUNTERFACTUAL_JOURNAL_REL}"
        return 0
    fi
    if [[ -z "$file" || -z "$line" || -z "$mutated" || -z "$original" ]]; then
        warn "warning: a counterfactual journal is present but unreadable: ${COUNTERFACTUAL_JOURNAL_REL}"
        warn "It names no pre-image, so nothing was restored. Remove it once the tree is known good: rm -f ${COUNTERFACTUAL_JOURNAL_REL}"
        return 0
    fi
    case "$file" in
        /*|*..*)
            warn "warning: a counterfactual journal names an unsafe path, so nothing was restored."
            return 0
            ;;
    esac
    if [[ ! "$line" =~ ^[1-9][0-9]*$ ]]; then
        warn "warning: a counterfactual journal names an invalid line number, so nothing was restored."
        return 0
    fi
    if [[ ! -f "$ROOT/$file" ]]; then
        warn "warning: a counterfactual journal names ${file}, which is not in this project any more. Dropping it: ${COUNTERFACTUAL_JOURNAL_REL}"
        rm -f "$path"
        return 0
    fi
    current="$(sed -n "${line}p" "$ROOT/$file")"
    if [[ "$current" == "$mutated" ]]; then
        if counterfactual_replace_line "$ROOT/$file" "$line" "$original"; then
            info "restored ${file}:${line} — a previous counterfactual run was killed mid-substitution"
            rm -f "$path"
        else
            warn "warning: could not restore ${file}:${line}. The pre-image is still in ${COUNTERFACTUAL_JOURNAL_REL}."
        fi
    elif [[ "$current" == "$original" ]]; then
        info "${file}:${line} is already the pre-image — the killed run had put it back"
        rm -f "$path"
    else
        hits=""
        if grep -q -F -x -- "$mutated" "$ROOT/$file" 2>/dev/null; then
            hits="$(grep -n -F -x -- "$mutated" "$ROOT/$file")"
        fi
        count=0
        if [[ -n "$hits" ]]; then
            count="$(printf '%s\n' "$hits" | wc -l | tr -d '[:space:]')"
        fi
        if [[ "$count" -eq 1 ]]; then
            found="${hits%%:*}"
            if counterfactual_replace_line "$ROOT/$file" "$found" "$original"; then
                info "restored ${file}:${found} — the journal named line ${line}, which has moved"
                rm -f "$path"
            else
                warn "warning: could not restore ${file}:${found}. The pre-image is still in ${COUNTERFACTUAL_JOURNAL_REL}."
            fi
        else
            warn "warning: ${file}:${line} is neither the journal's pre-image nor its substitution, and the substitution occurs ${count} time(s) in ${file}, so it was left alone — it has been edited since the killed run. Remove the journal once the tree is known good: rm -f ${COUNTERFACTUAL_JOURNAL_REL}"
        fi
    fi
    return 0
}

counterfactual_write_verdict() {
    local verdict="$1" checked="$2" killed="$3" survived="$4" skipped="$5" cap="$6"
    local source="${7:-}" cap_word="no" tmp
    if [[ "$cap" -ne 0 ]]; then
        cap_word="yes"
    fi
    mkdir -p "$ROOT/.cache"
    tmp="$ROOT/$COUNTERFACTUAL_VERDICT_REL.$$"
    printf 'verdict=%s checked=%s killed=%s survived=%s skipped=%s cap=%s\n' \
        "$verdict" "$checked" "$killed" "$survived" "$skipped" "$cap_word" > "$tmp"
    if [[ -n "$source" ]]; then
        printf 'source=%s\n' "$source" >> "$tmp"
    fi
    mv -f "$tmp" "$ROOT/$COUNTERFACTUAL_VERDICT_REL"
}

counterfactual_vacuous_exit() {
    local reason="$1" skipped="${2:-0}" cap="${3:-0}"
    counterfactual_write_verdict VACUOUS 0 0 0 "$skipped" "$cap"
    printf 'VACUOUS: 0 substitution executed (%s) — a suite that passes on 0 substitution proves nothing.\n' "$reason"
    exit 1
}

main() {
    if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
        refuse "tests/counterfactual.sh must run inside the project DDEV container."
    fi
    ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
    cd "$ROOT"

    COUNTERFACTUAL_LOCK_HELD=0
    work=""

    cleanup() {
        local status=$?
        set +e
        counterfactual_recover
        if [[ -n "${work:-}" && -d "$work" ]]; then
            rm -rf "$work"
        fi
        counterfactual_unlock
        set -e
        return "$status"
    }

    # One writer at a time, and the lock comes before the repair: recovery is
    # an edit to the same file another run may be substituting into.
    counterfactual_lock
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP

    # Before anything else, and before the diff is even read: a journal left by
    # a killed run means the tree is not what git thinks it is.
    counterfactual_recover

    # Project-owned reviewable opt-out (Q10): present = named refusal, never a
    # silent skip. The factory command refuses before launching; this is the
    # in-target backstop for a direct invocation.
    if [[ -e "$ROOT/.config/mutation.env" || -L "$ROOT/.config/mutation.env" ]]; then
        if [[ -L "$ROOT/.config/mutation.env" || ! -f "$ROOT/.config/mutation.env" ]]; then
            refuse ".config/mutation.env is not a regular file (symlink refused)"
        fi
        refuse "counterfactual refused: mutation opt-out present at .config/mutation.env (delete the file to re-enable; never a silent skip)"
    fi

    if ! counterfactual_test_layer_present; then
        if [[ -f "$ROOT/style.css" ]] && grep -qiE '^[[:space:]/#*@]*Theme Name[[:space:]]*:' "$ROOT/style.css"; then
            refuse "no test layer: themes carry no test layer in this harness — a mutation only means something if a suite can disagree with it."
        fi
        refuse "no test layer: no plugin header (Plugin Name:) found in a root PHP file — a mutation only means something if a suite can disagree with it."
    fi

    config=""
    if ! config="$(counterfactual_tests_config)"; then
        refuse "no PHPUnit config declares a directory containing tests. A mutation only means something if a suite can disagree with it."
    fi
    step "Counterfactual check on the diff (${config})"

    if [[ ! -f "$ROOT/vendor/bin/phpunit" ]]; then
        refuse "vendor/bin/phpunit is missing. Install it first (composer install; floor: phpunit/phpunit ^9.6)."
    fi

    base="$(mutation_base)"
    step "Diff base: ${base}"

    scope_paths=()
    while IFS= read -r scope_path; do
        if [[ -n "$scope_path" ]]; then
            scope_paths+=("$scope_path")
        fi
    done < <(counterfactual_code_paths)

    targets=""
    if ! targets="$(git diff -U0 --diff-filter=AM "$base" -- "${scope_paths[@]}" | awk '
        /^\+\+\+ b\// { file = substr($0, 7); next }
        /^@@/ { if (match($0, /\+[0-9]+/)) { ln = substr($0, RSTART + 1, RLENGTH - 1) + 0 } next }
        /^\+/ { print file ":" ln; ln++; next }
        /^-/  { next }
        { if (ln) ln++ }
    ' | sort -u)"; then
        refuse "git diff against '${base}' failed"
    fi

    if [[ -z "$targets" ]]; then
        info "no changed line in scope — nothing to check"
        counterfactual_vacuous_exit "no changed line in scope"
    fi

    candidates=""
    outside_code=0
    spaceship_only=0
    while IFS= read -r target; do
        if [[ -z "$target" ]]; then
            continue
        fi
        file="${target%:*}"
        line="${target##*:}"
        original=""
        if [[ -f "$ROOT/$file" ]]; then
            original="$(sed -n "${line}p" "$ROOT/$file")"
        fi
        if [[ -z "$original" ]]; then
            continue
        fi
        matched=""
        while IFS= read -r pattern && IFS= read -r replacement; do
            if [[ -z "$pattern" ]]; then
                continue
            fi
            if [[ -n "$(counterfactual_find "$original" "$pattern")" ]]; then
                candidates="${candidates}${file}:${line}"$'\t'"${pattern}"$'\t'"${replacement}"$'\n'
                matched=1
                break
            fi
        done < <(counterfactual_patterns)
        if [[ -z "$matched" ]]; then
            if [[ "$original" == *"<=>"* ]]; then
                spaceship_only=$(( spaceship_only + 1 ))
            elif [[ "$original" == *"=="* || "$original" == *"true"* || "$original" == *"(int)"* || "$original" == *"min("* ]]; then
                outside_code=$(( outside_code + 1 ))
            fi
        fi
    done <<< "$targets"

    if [[ "$spaceship_only" -gt 0 ]]; then
        printf '  %s changed line(s) carry `<=` only inside a `<=>` — the spaceship operator, not a comparison — so nothing was substituted\n' "$spaceship_only"
    fi
    if [[ "$outside_code" -gt 0 ]]; then
        printf '  %s changed line(s) carry a token only inside a string literal or a comment, so nothing was substituted\n' "$outside_code"
    fi

    if [[ -z "$candidates" ]]; then
        info "no changed line in scope carries a substitution — nothing to check"
        counterfactual_vacuous_exit "no substitutable changed line in scope"
    fi

    substitutable="$(printf '%s' "$candidates" | grep -c .)"
    info "  ${substitutable} substitutable changed line(s)"

    limit="${HARNESS_COUNTERFACTUAL_MAX:-$COUNTERFACTUAL_MAX_DEFAULT}"
    if [[ ! "$limit" =~ ^[1-9][0-9]*$ ]]; then
        refuse "HARNESS_COUNTERFACTUAL_MAX must be a positive integer (received '${limit}')"
    fi

    # Replay cache (Q3): keyed on the frozen sha256 schema. Replay is enabled
    # only when the launcher-provided factory commit and tool/runtime version
    # lines are available; otherwise the check runs for real (fail-closed,
    # never a skipped run) with a named warning.
    replay_enabled=0
    replay_key=""
    replay_disabled_reason=""
    factory_commit="${HARNESS_FACTORY_COMMIT:-}"
    factory_tree_sha256="${HARNESS_FACTORY_TREE_SHA256:-}"
    tool_version="$(counterfactual_tool_version)"
    if [[ ! "$factory_commit" =~ ^[0-9a-f]{40}$ ]]; then
        replay_disabled_reason="HARNESS_FACTORY_COMMIT unavailable or invalid"
    elif [[ ! "$factory_tree_sha256" =~ ^[0-9a-f]{64}$ ]]; then
        replay_disabled_reason="HARNESS_FACTORY_TREE_SHA256 unavailable or invalid"
    elif [[ -z "$tool_version" || "$tool_version" == *$'\n'* ]]; then
        replay_disabled_reason="tool version line empty (tool missing?)"
    fi
    phpunit_version=""
    if [[ -z "$replay_disabled_reason" ]]; then
        phpunit_version="$(counterfactual_phpunit_version)"
        if [[ -z "$phpunit_version" ]]; then
            replay_disabled_reason="PHPUnit version line empty (tool missing?)"
        fi
    fi
    php_version=""
    if [[ -z "$replay_disabled_reason" ]]; then
        php_version="$(counterfactual_php_version)"
        if [[ -z "$php_version" ]]; then
            replay_disabled_reason="PHP runtime version unavailable"
        fi
    fi
    if [[ -z "$replay_disabled_reason" ]]; then
        runtime_sha256="$(counterfactual_file_sha256 "$ROOT/tests/counterfactual.sh")"
        config_sha256="$(counterfactual_file_sha256 "$ROOT/$config")"
        extensions_sha256="$(counterfactual_php_extensions_sha256)"
        driver="$(counterfactual_coverage_driver)"
        sources_sha256="$(counterfactual_sources_sha256)"
        tests_sha256="$(counterfactual_tests_sha256)"
        changed_lines_sha256="$(printf '%s\n' "$targets" | sha256sum | cut -d' ' -f1)"
        if [[ -z "$runtime_sha256" || -z "$config_sha256" || -z "$extensions_sha256" || -z "$sources_sha256" || -z "$tests_sha256" || -z "$changed_lines_sha256" ]]; then
            replay_disabled_reason="replay key inputs unavailable"
        else
            replay_key="$(counterfactual_replay_key "$tool_version" "$factory_commit" "$runtime_sha256" "$driver" "$php_version" "$extensions_sha256" "$phpunit_version" "$config_sha256" "$sources_sha256" "$tests_sha256" "$base" "$changed_lines_sha256" "$factory_tree_sha256")"
            if [[ ! "$replay_key" =~ ^[0-9a-f]{64}$ ]]; then
                replay_disabled_reason="replay key computation failed"
            else
                replay_enabled=1
            fi
        fi
    fi

    if [[ "$replay_enabled" -eq 1 ]]; then
        replay_dir="$ROOT/$COUNTERFACTUAL_REPLAY_ROOT"
        if [[ -L "$ROOT/.cache" || -L "$replay_dir" ]]; then
            refuse ".cache and .cache/gate-results must not be symbolic links"
        fi
        if [[ -e "$replay_dir" && ! -d "$replay_dir" ]]; then
            refuse ".cache/gate-results is not a directory"
        fi
        cached=""
        if cached="$(counterfactual_read_replay_cache "$replay_key")"; then
            IFS='|' read -r c_verdict c_checked c_killed c_survived c_skipped c_cap <<< "$cached"
            info "counterfactual: this gate already passed on this exact tree, with this tool and this runtime"
            info "  replayed, not run — the report the run produced is still in .cache/"
            info "  to run it for real: ${COUNTERFACTUAL_REPLAY_INVALIDATION}"
            info "  verdict=${c_verdict} checked=${c_checked} killed=${c_killed} survived=${c_survived} skipped=${c_skipped} cap=${c_cap}"
            counterfactual_write_verdict "$c_verdict" "$c_checked" "$c_killed" "$c_survived" "$c_skipped" 0 replayed
            printf 'counterfactual: PASS checked=%s killed=%s survived=0 skipped=%s (replayed, not run)\n' \
                "$c_checked" "$c_killed" "$c_skipped"
            exit 0
        fi
    else
        warn "warning: replay disabled: ${replay_disabled_reason}"
    fi

    # A red suite before any substitution would make every substitution look
    # like a kill: prove the unchanged tree green first.
    if ! counterfactual_suite_run "$config"; then
        refuse "the suite does not pass before any substitution, so a surviving mutation would mean nothing. Fix the suite first (config: ${config})."
    fi

    total="$substitutable"
    checked=0
    killed=0
    survived=0
    skipped=0
    seen=0
    cap_hit=0

    work="$(mktemp -d "${TMPDIR:-/tmp}/wp-harness-counterfactual.XXXXXXXX")"

    while IFS=$'\t' read -r target pattern replacement; do
        if [[ -z "$target" ]]; then
            continue
        fi
        if (( checked >= limit )); then
            cap_hit=1
            break
        fi
        seen=$(( seen + 1 ))
        file="${target%:*}"
        line="${target##*:}"
        if [[ ! -f "$ROOT/$file" ]]; then
            continue
        fi
        pre_image="$(sed -n "${line}p" "$ROOT/$file")"
        offset=""
        if ! offset="$(counterfactual_find "$pre_image" "$pattern")"; then
            continue
        fi
        if [[ -z "$offset" ]]; then
            continue
        fi
        end=$(( offset + ${#pattern} ))
        substituted="${pre_image:0:offset}${replacement}${pre_image:end}"
        if [[ "$substituted" == "$pre_image" ]]; then
            continue
        fi

        cp "$ROOT/$file" "$work/current"
        counterfactual_journal_write "$file" "$line" "$substituted" "$pre_image"

        if ! counterfactual_replace_line "$ROOT/$file" "$line" "$substituted"; then
            cp "$work/current" "$ROOT/$file"
            counterfactual_journal_clear
            continue
        fi

        # A mutation that does not parse proves nothing: the suite would fail
        # for a reason unrelated to the assertion. Discarded, not counted.
        if ! php -l "$ROOT/$file" >/dev/null 2>&1; then
            cp "$work/current" "$ROOT/$file"
            counterfactual_journal_clear
            skipped=$(( skipped + 1 ))
            info "  SKIPPED ${target}  ${pattern} -> ${replacement}  not valid PHP (discarded, not counted as a kill)"
            continue
        fi

        checked=$(( checked + 1 ))
        status=0
        if counterfactual_suite_run "$config"; then
            status=0
        else
            status=$?
        fi
        if [[ "$status" -eq 0 ]]; then
            survived=$(( survived + 1 ))
            info "  SURVIVED ${target}  ${pattern} -> ${replacement}  (the suite still passes: nothing it asserts depends on this line)"
        else
            killed=$(( killed + 1 ))
            info "  KILLED ${target}  ${pattern} -> ${replacement}  (suite exit ${status})"
        fi
        cp "$work/current" "$ROOT/$file"
        counterfactual_journal_clear
    done <<< "$candidates"

    printf '\n  %s checked of %s substitutable changed line(s): %s killed, %s survived' \
        "$checked" "$total" "$killed" "$survived"
    if [[ "$skipped" -gt 0 ]]; then
        printf ', %s not valid PHP' "$skipped"
    fi
    printf '\n'

    if (( cap_hit != 0 )); then
        warn "CAP reached: only ${checked} of the ${total} substitutable changed line(s) were checked (HARNESS_COUNTERFACTUAL_MAX=${limit}). Re-run with HARNESS_COUNTERFACTUAL_MAX=${total} to cover the whole diff."
    fi

    if [[ "$checked" -eq 0 ]]; then
        counterfactual_vacuous_exit "${total} substitutable changed line(s), ${skipped} discarded as not valid PHP" "$skipped" "$cap_hit"
    fi

    if (( survived > 0 )); then
        counterfactual_write_verdict SURVIVED "$checked" "$killed" "$survived" "$skipped" "$cap_hit"
        printf '\nFAIL: %s mutation(s) survived: the suite runs that line and still passes with it changed, so nothing it asserts depends on it. That is the finding this command exists to produce.\n' "$survived" >&2
        exit 1
    fi

    verdict_source=""
    if [[ "$replay_enabled" -eq 1 ]]; then
        # Only an uncapped PASS is stored: a cap-limited PASS checked only a
        # subset and must never replay as the whole diff's verdict.
        if [[ "$cap_hit" -eq 0 ]]; then
            counterfactual_store_replay_cache "$replay_key" "$checked" "$killed" "$skipped"
        fi
        verdict_source="real"
    fi
    counterfactual_write_verdict PASS "$checked" "$killed" "$survived" "$skipped" "$cap_hit" "$verdict_source"
    printf 'counterfactual: PASS checked=%s killed=%s survived=0 skipped=%s\n' \
        "$checked" "$killed" "$skipped"
    exit 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
