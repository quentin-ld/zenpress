#!/usr/bin/env bash
# Mutation testing (Infection) — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# Wave W5.2, relay R3 (owner decisions Q2, Q5, Q7, Q8, Q9, Q10, Q12):
#   - Infection is project-owned with a proven floor (>= 0.35.0, see below);
#     absent or older binaries are refused by name with an install command;
#   - the managed config is `.config/infection.json` (delivered by update);
#   - PHPUnit coverage is produced by the W5.1 coverage driver
#     (`tests/run-coverage.sh --config ... --infection-xml ...`) and handed to
#     Infection as an existing PHPUnit XML coverage directory + junit.xml;
#     Infection never discovers/runs the initial tests itself (legacy verified
#     2x: phpUnit.configDir picked the wrong config, --test-framework-extra-args
#     was ineffective). An empty/invalid coverage report is refused before
#     Infection — every mutant would survive and the report would be noise;
#   - the baseline suite is proven green BEFORE any mutation; red suite =
#     named refusal with the tree intact;
#   - Infection's JSON report is classified into named classes: killed,
#     survived, timeout, errored, syntax_errors, not_covered, skipped, ignored.
#     TIMEOUT != KILLED (Q5): timeouts are excluded from both numerator and
#     denominator of MSI/covered-MSI and named with a warning; a timeout is
#     never counted as a kill (legacy counted it and reported MSI 100% with
#     31/41 timeouts);
#   - thresholds (Q8): default MSI 70 / covered-MSI 80, overridable per project
#     in the project-owned reviewable `.config/mutation-thresholds.env`
#     (literal MIN_MSI=.. / MIN_COVERED_MSI=.. lines, strict grammar);
#     threshold failure = named non-green exit citing measured values;
#   - VACUOUS (Q2, fail-closed): Total: 0 mutants = named VACUOUS verdict,
#     non-green exit, with the legacy diagnostics ported: structural (no
#     class — Infection mutates only class methods) vs coverage gap (classes
#     exist but the diff touched no executed line), with counts;
#   - diff base (Q7) is reused from the shared sourceable `mutation_base`
#     function in tests/counterfactual.sh (override/pre-upstream/HEAD fallback);
#   - PASS replay cache (Q3, R4 schema): sha256 key over the frozen 14-field
#     material (gate=mutation, tool_version=Infection version LINE,
#     factory_commit, factory tree state sha256 (HEAD + sorted status
#     porcelain; dirty factory = different key), runtime bytes
#     tests/mutation.sh, coverage driver, PHP
#     version, sorted extensions, PHPUnit version LINE, config_sha256 over
#     PHPUnit config + managed Infection config + thresholds file, sources
#     tree, tests tree, diff base, changed lines). Only an uncapped PASS is
#     stored; FAIL/VACUOUS/refusals are never stored; every replay prints
#     "replayed, not run" and `rm -rf .cache/gate-results`; the verdict file
#     `.cache/mutation-verdict` carries `source=real|replayed` visible to
#     doctor/status. The key cannot name a flaky test, a shared resource or a
#     machine under load: invalidation + labeling are the documented answer.
#
# Proven floor: Infection 0.35.0 installs and runs end to end with PHP 8.4 in
# the factory container (see the R3 proof; legacy constraint ^0.35). Runtime
# refusal below 0.35.0. Install instruction:
#   composer require --dev infection/infection:^0.35
#
# DDEV guard: this script must run inside the project DDEV container.
# Exit codes: 0 PASS (or stored PASS replayed); 1 FAIL thresholds / VACUOUS /
# survivors below threshold (non-green); 2 refusal (missing/old Infection,
# missing config, no test layer, no PHPUnit config with tests, opt-out, red
# baseline suite, coverage failure, invalid thresholds/config/report).
set -euo pipefail
export LC_ALL=C

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    printf 'Error: %s\n' "tests/mutation.sh must run inside the project DDEV container." >&2
    exit 2
fi

if [[ ! -f "$ROOT/tests/counterfactual.sh" || -L "$ROOT/tests/counterfactual.sh" ]]; then
    printf 'Error: %s\n' "tests/counterfactual.sh is missing or not a regular file — mutation reuses its shared mutation_base contract; apply the harness update first." >&2
    exit 2
fi

# Shared contract from R1: mutation_base (Q7), PHPUnit config detection,
# runtime probes, sources/tests hashes, suite runner and output helpers.
# shellcheck source=/dev/null
. "$ROOT/tests/counterfactual.sh"

MUTATION_TOOL_MIN_VERSION="0.35.0"
MUTATION_INFECTION_CONFIG=".config/infection.json"
MUTATION_THRESHOLDS_FILE=".config/mutation-thresholds.env"
MUTATION_VERDICT_REL=".cache/mutation-verdict"
MUTATION_REPLAY_ROOT=".cache/gate-results"
MUTATION_REPLAY_INVALIDATION="rm -rf .cache/gate-results"
MUTATION_COVERAGE_DIR=".cache/infection/coverage"
MUTATION_LOG_DIR=".cache/infection"
MUTATION_MIN_MSI_DEFAULT=70
MUTATION_MIN_COVERED_MSI_DEFAULT=80
MUTATION_CONFIG_LINK=""

mutation_cleanup() {
    local status=$?
    set +e
    if [[ -n "${MUTATION_CONFIG_LINK:-}" && -L "$MUTATION_CONFIG_LINK" ]]; then
        rm -f "$MUTATION_CONFIG_LINK"
    fi
    set -e
    return "$status"
}

mutation_parse_thresholds() {
    MUTATION_MIN_MSI="$MUTATION_MIN_MSI_DEFAULT"
    MUTATION_MIN_COVERED_MSI="$MUTATION_MIN_COVERED_MSI_DEFAULT"
    local file="$ROOT/$MUTATION_THRESHOLDS_FILE"
    local line="" stripped="" key="" value="" seen_msi=0 seen_cov=0
    if [[ -L "$file" ]]; then
        refuse "${MUTATION_THRESHOLDS_FILE} must not be a symbolic link"
    fi
    if [[ ! -e "$file" ]]; then
        return 0
    fi
    if [[ ! -f "$file" ]]; then
        refuse "${MUTATION_THRESHOLDS_FILE} is not a regular file"
    fi
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line//$'\r'/}"
        stripped="${line#"${line%%[![:space:]]*}"}"
        stripped="${stripped%"${stripped##*[![:space:]]}"}"
        if [[ -z "$stripped" || "$stripped" == \#* ]]; then
            continue
        fi
        if [[ ! "$stripped" =~ ^(MIN_MSI|MIN_COVERED_MSI)=([0-9]+(\.[0-9]+)?)$ ]]; then
            refuse "${MUTATION_THRESHOLDS_FILE}: invalid line (expected MIN_MSI=<0-100> or MIN_COVERED_MSI=<0-100>, or # comment): ${line}"
        fi
        key="${BASH_REMATCH[1]}"
        value="${BASH_REMATCH[2]}"
        if ! awk -v value="$value" 'BEGIN { exit !(value + 0 >= 0 && value + 0 <= 100) }'; then
            refuse "${MUTATION_THRESHOLDS_FILE}: ${key} must be between 0 and 100 (received ${value})"
        fi
        if [[ "$key" == "MIN_MSI" ]]; then
            if [[ "$seen_msi" -ne 0 ]]; then
                refuse "${MUTATION_THRESHOLDS_FILE}: duplicate MIN_MSI"
            fi
            seen_msi=1
            MUTATION_MIN_MSI="$value"
        else
            if [[ "$seen_cov" -ne 0 ]]; then
                refuse "${MUTATION_THRESHOLDS_FILE}: duplicate MIN_COVERED_MSI"
            fi
            seen_cov=1
            MUTATION_MIN_COVERED_MSI="$value"
        fi
    done < "$file"
}

mutation_infection_version_line() {
    local output="" first=""
    if output="$("$ROOT/vendor/bin/infection" --version 2>/dev/null)"; then
        :
    else
        output=""
    fi
    first="${output%%$'\n'*}"
    first="${first//$'\r'/}"
    printf '%s' "$first"
}

mutation_infection_version_number() {
    local line="$1"
    if [[ "$line" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
    return 1
}

mutation_source_counts() {
    local scope_paths=() path files=0 classes=0 file
    while IFS= read -r path; do
        if [[ -n "$path" ]]; then
            scope_paths+=("$path")
        fi
    done < <(counterfactual_code_paths)
    while IFS= read -r file; do
        if [[ -z "$file" ]]; then
            continue
        fi
        files=$(( files + 1 ))
        if grep -qE '^[[:space:]]*(final |abstract |readonly )?class[[:space:]]' "$ROOT/${file#./}"; then
            classes=$(( classes + 1 ))
        fi
    done < <( cd "$ROOT" && find "${scope_paths[@]}" -type f -name '*.php' | LC_ALL=C sort -u )
    printf '%s %s' "$classes" "$files"
}

mutation_prepare_phpunit_config_link() {
    local selected="$1"
    local link="$ROOT/.config/phpunit.xml.dist"
    if [[ "$selected" == ".config/phpunit.xml.dist" || "$selected" == ".config/phpunit.xml" ]]; then
        return 0
    fi
    if [[ -e "$link" || -L "$link" || -e "$ROOT/.config/phpunit.xml" || -L "$ROOT/.config/phpunit.xml" ]]; then
        return 0
    fi
    if [[ -L "$ROOT/.config" || ! -d "$ROOT/.config" ]]; then
        refuse ".config must be a real directory for Infection's phpUnit.configDir"
    fi
    if [[ "$selected" == .config/* ]]; then
        ln -s "$(basename "$selected")" "$link"
    else
        ln -s "../$selected" "$link"
    fi
    MUTATION_CONFIG_LINK="$link"
}

mutation_config_sha256() {
    local phpunit_config="$1"
    {
        printf 'phpunit\t%s\n' "$(counterfactual_file_sha256 "$ROOT/$phpunit_config")"
        printf 'infection\t%s\n' "$(counterfactual_file_sha256 "$ROOT/$MUTATION_INFECTION_CONFIG")"
        if [[ -f "$ROOT/$MUTATION_THRESHOLDS_FILE" ]]; then
            printf 'thresholds\t%s\n' "$(counterfactual_file_sha256 "$ROOT/$MUTATION_THRESHOLDS_FILE")"
        else
            printf 'thresholds\t-\n'
        fi
    } | sha256sum | cut -d' ' -f1
}

# Frozen sha256 replay key material (same 14-field schema as factory/replay.py).
mutation_replay_key() {
    local tool_version="$1" factory_commit="$2" runtime_sha256="$3"
    local coverage_driver="$4" php_version="$5" php_extensions_sha256="$6"
    local phpunit_version="$7" config_sha256="$8" sources_sha256="$9"
    local tests_sha256="${10}" diff_base="${11}" changed_lines_sha256="${12}"
    local factory_tree_sha256="${13}"
    {
        printf 'gate=%s\n' "mutation"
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

mutation_read_replay_cache() {
    local key="$1"
    local file="$ROOT/$MUTATION_REPLAY_ROOT/$key"
    local gate="" record_key="" verdict="" killed="" survived="" timeout=""
    local errored="" syntax_errors="" not_covered="" skipped="" ignored=""
    local msi="" covered_msi="" line="" name
    if [[ ! -f "$file" || -L "$file" ]]; then
        return 1
    fi
    while IFS= read -r line; do
        case "$line" in
            gate=*) gate="${line#gate=}" ;;
            key=*) record_key="${line#key=}" ;;
            verdict=*) verdict="${line#verdict=}" ;;
            killed=*) killed="${line#killed=}" ;;
            survived=*) survived="${line#survived=}" ;;
            timeout=*) timeout="${line#timeout=}" ;;
            errored=*) errored="${line#errored=}" ;;
            syntax_errors=*) syntax_errors="${line#syntax_errors=}" ;;
            not_covered=*) not_covered="${line#not_covered=}" ;;
            skipped=*) skipped="${line#skipped=}" ;;
            ignored=*) ignored="${line#ignored=}" ;;
            msi=*) msi="${line#msi=}" ;;
            covered_msi=*) covered_msi="${line#covered_msi=}" ;;
            *) return 1 ;;
        esac
    done < "$file"
    if [[ "$gate" != "mutation" || "$record_key" != "$key" || "$verdict" != "PASS" ]]; then
        return 1
    fi
    for name in killed survived timeout errored syntax_errors not_covered skipped ignored; do
        case "${!name}" in
            ''|*[!0-9]*) return 1 ;;
        esac
    done
    if (( killed + survived < 1 )); then
        return 1
    fi
    if [[ ! "$msi" =~ ^[0-9]+(\.[0-9]{1,2})?$ || ! "$covered_msi" =~ ^[0-9]+(\.[0-9]{1,2})?$ ]]; then
        return 1
    fi
    if ! awk -v value="$msi" 'BEGIN { exit !(value + 0 >= 0 && value + 0 <= 100) }'; then
        return 1
    fi
    if ! awk -v value="$covered_msi" 'BEGIN { exit !(value + 0 >= 0 && value + 0 <= 100) }'; then
        return 1
    fi
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' \
        "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" \
        "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi"
}

mutation_store_replay_cache() {
    local key="$1" killed="$2" survived="$3" timeout="$4" errored="$5"
    local syntax_errors="$6" not_covered="$7" skipped="$8" ignored="$9"
    local msi="${10}" covered_msi="${11}" dir tmp
    dir="$ROOT/$MUTATION_REPLAY_ROOT"
    if [[ -L "$ROOT/.cache" || -L "$dir" ]]; then
        refuse ".cache and .cache/gate-results must not be symbolic links"
    fi
    if [[ -e "$dir" && ! -d "$dir" ]]; then
        refuse ".cache/gate-results is not a directory"
    fi
    mkdir -p "$dir"
    tmp="$dir/.tmp.$$"
    printf 'gate=mutation\nkey=%s\nverdict=PASS\nkilled=%s\nsurvived=%s\ntimeout=%s\nerrored=%s\nsyntax_errors=%s\nnot_covered=%s\nskipped=%s\nignored=%s\nmsi=%s\ncovered_msi=%s\n' \
        "$key" "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" \
        "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi" > "$tmp"
    mv -f "$tmp" "$dir/$key"
}

mutation_write_verdict() {
    local verdict="$1" killed="$2" survived="$3" timeout="$4" errored="$5"
    local syntax_errors="$6" not_covered="$7" skipped="$8" ignored="$9"
    local msi="${10}" covered_msi="${11}" source="${12}" tmp
    mkdir -p "$ROOT/.cache"
    tmp="$ROOT/$MUTATION_VERDICT_REL.$$"
    printf 'verdict=%s killed=%s survived=%s timeout=%s errored=%s syntax_errors=%s not_covered=%s skipped=%s ignored=%s msi=%s covered_msi=%s\nsource=%s\n' \
        "$verdict" "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" \
        "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi" "$source" > "$tmp"
    mv -f "$tmp" "$ROOT/$MUTATION_VERDICT_REL"
}

mutation_validate_coverage() {
    local dir="$ROOT/$MUTATION_COVERAGE_DIR"
    local index="$dir/index.xml" junit="$dir/junit.xml"
    if [[ ! -f "$index" || -L "$index" || ! -f "$junit" || -L "$junit" ]]; then
        refuse "coverage generation produced no usable report (missing or non-regular ${MUTATION_COVERAGE_DIR}/index.xml or junit.xml); refusing to hand an empty/invalid coverage report to Infection — every mutant would survive and the report would be noise."
    fi
    if [[ ! -s "$index" || ! -s "$junit" ]]; then
        refuse "coverage generation produced an empty report (${MUTATION_COVERAGE_DIR}/index.xml or junit.xml); refusing to hand an empty/invalid coverage report to Infection — every mutant would survive and the report would be noise."
    fi
    if ! php -r '
        foreach (array_slice($argv, 1) as $file) {
            libxml_use_internal_errors(true);
            $xml = simplexml_load_file($file);
            if ($xml === false) {
                exit(1);
            }
        }
        exit(0);
    ' "$index" "$junit"; then
        refuse "coverage report is invalid XML (${MUTATION_COVERAGE_DIR}/index.xml or junit.xml); refusing to hand an empty/invalid coverage report to Infection — every mutant would survive and the report would be noise."
    fi
}

mutation_run_infection() {
    local coverage_dir="$1" base="$2" threads="$3"
    if [[ -f "$ROOT/.config/wp-tests.env" ]]; then
        (
            set -a
            # shellcheck disable=SC1091
            . "./.config/wp-tests.env"
            set +a
            export WP_TESTS_DIR="$PWD/${WP_TESTS_DIR:-}" \
                   WP_CORE_DIR="$PWD/${WP_CORE_DIR:-}" \
                   TMPDIR="$PWD/${TMPDIR:-}"
            php vendor/bin/infection \
                --configuration="$MUTATION_INFECTION_CONFIG" \
                --coverage="$coverage_dir" \
                --skip-initial-tests \
                --threads="$threads" \
                --git-diff-lines \
                --git-diff-base="$base" \
                --min-msi=0 \
                --min-covered-msi=0 \
                --no-progress
        )
    else
        php vendor/bin/infection \
            --configuration="$MUTATION_INFECTION_CONFIG" \
            --coverage="$coverage_dir" \
            --skip-initial-tests \
            --threads="$threads" \
            --git-diff-lines \
            --git-diff-base="$base" \
            --min-msi=0 \
            --min-covered-msi=0 \
            --no-progress
    fi
}

mutation_vacuous_exit() {
    local class_files="$1" source_files="$2"
    local class_word="classes" class_verb="appear"
    if [[ "$class_files" -eq 1 ]]; then
        class_word="class"
        class_verb="appears"
    fi
    if [[ "$class_files" -eq 0 ]]; then
        warn "warning: Infection found nothing to mutate, so the MSI threshold says nothing here (total=0)."
        warn "warning: VACUOUS is structural: classes=${class_files} of ${source_files} source file(s) declare a class — Infection mutates only class methods; a project written as global functions yields no mutants whatever its coverage. That is structural, not a testing gap."
    else
        warn "warning: Infection found nothing to mutate, so the MSI threshold says nothing here (total=0)."
        warn "warning: VACUOUS is a coverage gap: classes=${class_files} of ${source_files} source file(s) (${class_word} ${class_verb} in ${class_files} of ${source_files} source file(s)), but this diff touched no line the coverage report marks as executed — the gate cannot protect code the suite never runs."
    fi
    mutation_write_verdict VACUOUS 0 0 0 0 0 0 0 0 0.00 0.00 real
    printf 'VACUOUS: 0 mutants generated (infection total=0; classes=%s of %s source file(s)) — a suite that passes on 0 mutants proves nothing.\n' \
        "$class_files" "$source_files"
    exit 1
}

main() {
    if [[ -L "$ROOT/.cache" ]]; then
        refuse ".cache must not be a symbolic link"
    fi

    # Project-owned reviewable opt-out (Q10, shared with counterfactual): the
    # factory command refuses before launching; this is the in-target backstop.
    if [[ -e "$ROOT/.config/mutation.env" || -L "$ROOT/.config/mutation.env" ]]; then
        if [[ -L "$ROOT/.config/mutation.env" || ! -f "$ROOT/.config/mutation.env" ]]; then
            refuse ".config/mutation.env is not a regular file (symlink refused)"
        fi
        refuse "mutation refused: mutation opt-out present at .config/mutation.env (delete the file to re-enable; never a silent skip)"
    fi

    if ! counterfactual_test_layer_present; then
        if [[ -f "$ROOT/style.css" ]] && grep -qiE '^[[:space:]/#*@]*Theme Name[[:space:]]*:' "$ROOT/style.css"; then
            refuse "no test layer: themes carry no test layer in this harness — a mutation only means something if a suite can disagree with it."
        fi
        refuse "no test layer: no plugin header (Plugin Name:) found in a root PHP file — a mutation only means something if a suite can disagree with it."
    fi

    config=""
    if ! config="$(counterfactual_tests_config)"; then
        refuse "no PHPUnit config declares a directory containing tests. Infection changes the code and asks the suite which mutants survived. With no suite to ask, every mutant survives and the report is noise."
    fi
    step "Mutation testing on the diff (${config})"

    if [[ ! -f "$ROOT/$MUTATION_INFECTION_CONFIG" || -L "$ROOT/$MUTATION_INFECTION_CONFIG" ]]; then
        refuse "no managed Infection config at ${MUTATION_INFECTION_CONFIG}. Apply the harness update first."
    fi
    if ! php -r '
        $raw = @file_get_contents($argv[1]);
        if ($raw === false) { exit(1); }
        $data = json_decode($raw, true);
        if (!is_array($data)) { exit(1); }
        exit(0);
    ' "$ROOT/$MUTATION_INFECTION_CONFIG"; then
        refuse "managed Infection config ${MUTATION_INFECTION_CONFIG} is not valid JSON"
    fi

    if [[ ! -f "$ROOT/vendor/bin/phpunit" || ! -x "$ROOT/vendor/bin/phpunit" ]]; then
        refuse "vendor/bin/phpunit is missing or not executable. Install it first (composer install; floor: phpunit/phpunit ^9.6)."
    fi

    if [[ ! -x "$ROOT/vendor/bin/infection" ]]; then
        refuse "infection is not installed. Add it once: composer require --dev infection/infection:^0.35 (proven floor: ${MUTATION_TOOL_MIN_VERSION} on PHP 8.4)."
    fi
    infection_version_line="$(mutation_infection_version_line)"
    if [[ -z "$infection_version_line" ]]; then
        refuse "could not read vendor/bin/infection --version; refusing to run an unidentifiable Infection binary. Reinstall: composer require --dev infection/infection:^0.35"
    fi
    if ! infection_version="$(mutation_infection_version_number "$infection_version_line")"; then
        refuse "could not parse an Infection version number from '${infection_version_line}'; refusing to run. Reinstall: composer require --dev infection/infection:^0.35"
    fi
    floor_ok=0
    if php -r 'exit(version_compare($argv[1], $argv[2], ">=") ? 0 : 1);' "$infection_version" "$MUTATION_TOOL_MIN_VERSION"; then
        floor_ok=1
    fi
    if [[ "$floor_ok" -ne 1 ]]; then
        refuse "infection version ${infection_version} is below the proven floor ${MUTATION_TOOL_MIN_VERSION} (network/PHP 8.4 e2e). Upgrade: composer require --dev infection/infection:^0.35"
    fi

    if ! grep -q '<coverage' "$ROOT/$config"; then
        refuse "${config} declares no <coverage> section. PHPUnit writes no report without one, and Infection reports that as invalid coverage. Add the paths the suite covers: <coverage><include><directory suffix=\".php\">../inc</directory></include></coverage>"
    fi

    mutation_parse_thresholds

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
        info "no changed line in the mutation scope — nothing to mutate"
        read -r vacuous_classes vacuous_files <<< "$(mutation_source_counts)"
        mutation_vacuous_exit "$vacuous_classes" "$vacuous_files"
    fi

    # Replay cache (Q3): same 14-field schema as counterfactual (R2/R4).
    replay_enabled=0
    replay_key=""
    replay_disabled_reason=""
    factory_commit="${HARNESS_FACTORY_COMMIT:-}"
    factory_tree_sha256="${HARNESS_FACTORY_TREE_SHA256:-}"
    if [[ ! "$factory_commit" =~ ^[0-9a-f]{40}$ ]]; then
        replay_disabled_reason="HARNESS_FACTORY_COMMIT unavailable or invalid"
    elif [[ ! "$factory_tree_sha256" =~ ^[0-9a-f]{64}$ ]]; then
        replay_disabled_reason="HARNESS_FACTORY_TREE_SHA256 unavailable or invalid"
    elif [[ -z "$infection_version_line" ]]; then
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
        runtime_sha256="$(counterfactual_file_sha256 "$ROOT/tests/mutation.sh")"
        config_sha256="$(mutation_config_sha256 "$config")"
        extensions_sha256="$(counterfactual_php_extensions_sha256)"
        driver="$(counterfactual_coverage_driver)"
        sources_sha256="$(counterfactual_sources_sha256)"
        tests_sha256="$(counterfactual_tests_sha256)"
        changed_lines_sha256="$(printf '%s\n' "$targets" | sha256sum | cut -d' ' -f1)"
        if [[ -z "$runtime_sha256" || -z "$config_sha256" || -z "$extensions_sha256" || -z "$sources_sha256" || -z "$tests_sha256" || -z "$changed_lines_sha256" ]]; then
            replay_disabled_reason="replay key inputs unavailable"
        else
            replay_key="$(mutation_replay_key "$infection_version_line" "$factory_commit" "$runtime_sha256" "$driver" "$php_version" "$extensions_sha256" "$phpunit_version" "$config_sha256" "$sources_sha256" "$tests_sha256" "$base" "$changed_lines_sha256" "$factory_tree_sha256")"
            if [[ ! "$replay_key" =~ ^[0-9a-f]{64}$ ]]; then
                replay_disabled_reason="replay key computation failed"
            else
                replay_enabled=1
            fi
        fi
    fi

    if [[ "$replay_enabled" -eq 1 ]]; then
        replay_dir="$ROOT/$MUTATION_REPLAY_ROOT"
        if [[ -L "$replay_dir" ]]; then
            refuse ".cache/gate-results must not be a symbolic link"
        fi
        if [[ -e "$replay_dir" && ! -d "$replay_dir" ]]; then
            refuse ".cache/gate-results is not a directory"
        fi
        cached=""
        if cached="$(mutation_read_replay_cache "$replay_key")"; then
            IFS='|' read -r c_killed c_survived c_timeout c_errored c_syntax c_not_covered c_skipped c_ignored c_msi c_covered_msi <<< "$cached"
            if [[ "$c_timeout" -gt 0 ]]; then
                warn "warning: replayed verdict includes timeout=${c_timeout} mutant(s) excluded from the MSI numerator and denominator (timeout != killed) — timeouts are never counted as kills."
            fi
            info "mutation: this gate already passed on this exact tree, with this tool and this runtime"
            info "  replayed, not run — the report the run produced is still in .cache/"
            info "  to run it for real: ${MUTATION_REPLAY_INVALIDATION}"
            info "  verdict=PASS killed=${c_killed} survived=${c_survived} timeout=${c_timeout} errored=${c_errored} syntax_errors=${c_syntax} not_covered=${c_not_covered} skipped=${c_skipped} ignored=${c_ignored} msi=${c_msi} covered_msi=${c_covered_msi}"
            mutation_write_verdict PASS "$c_killed" "$c_survived" "$c_timeout" "$c_errored" "$c_syntax" "$c_not_covered" "$c_skipped" "$c_ignored" "$c_msi" "$c_covered_msi" replayed
            printf 'mutation: PASS killed=%s survived=%s timeout=%s msi=%s%% covered_msi=%s%% (replayed, not run)\n' \
                "$c_killed" "$c_survived" "$c_timeout" "$c_msi" "$c_covered_msi"
            exit 0
        fi
    else
        warn "warning: replay disabled: ${replay_disabled_reason}"
    fi

    # Baseline suite green before any mutation (Q2/Q6 pattern): a red suite
    # makes every mutant look killed or invalid; refuse with the tree intact.
    if ! counterfactual_suite_run "$config"; then
        refuse "the suite does not pass before any mutation, so a surviving mutation would mean nothing. Fix the suite first (config: ${config})."
    fi

    trap mutation_cleanup EXIT INT TERM HUP
    mutation_prepare_phpunit_config_link "$config"

    if [[ -L "$ROOT/.cache/infection" ]]; then
        refuse ".cache/infection must not be a symbolic link"
    fi
    mkdir -p "$ROOT/$MUTATION_LOG_DIR"
    rm -rf "$ROOT/$MUTATION_COVERAGE_DIR"
    mkdir -p "$ROOT/$MUTATION_COVERAGE_DIR"
    rm -f "$ROOT/$MUTATION_LOG_DIR/infection.json" \
          "$ROOT/$MUTATION_LOG_DIR/infection-summary.log" \
          "$ROOT/$MUTATION_LOG_DIR/infection.log"

    suite="unit"
    if [[ "$config" == *integration* ]]; then
        suite="integration"
    fi
    coverage_status=0
    if bash tests/run-coverage.sh --suite "$suite" --config "$config" \
        --infection-xml "$ROOT/$MUTATION_COVERAGE_DIR"; then
        coverage_status=0
    else
        coverage_status=$?
    fi
    if [[ "$coverage_status" -ne 0 ]]; then
        refuse "coverage generation failed (tests/run-coverage.sh exit ${coverage_status}); refusing to hand an empty/invalid coverage report to Infection — every mutant would survive and the report would be noise."
    fi
    mutation_validate_coverage

    threads=""
    if ! threads="$(nproc 2>/dev/null)"; then
        threads=""
    fi
    threads="${threads//[[:space:]]/}"
    if [[ ! "$threads" =~ ^[1-9][0-9]*$ ]]; then
        threads=4
    fi

    step "Mutation testing on the diff against ${base}"
    infection_rc=0
    if mutation_run_infection "$ROOT/$MUTATION_COVERAGE_DIR" "$base" "$threads"; then
        infection_rc=0
    else
        infection_rc=$?
    fi
    if [[ "$infection_rc" -ne 0 ]]; then
        refuse "Infection failed (exit ${infection_rc}); refusing to classify a partial run. Fix the Infection/coverage/config error above and re-run."
    fi

    report="$ROOT/$MUTATION_LOG_DIR/infection.json"
    if [[ ! -f "$report" || -L "$report" ]]; then
        refuse "Infection finished without writing ${MUTATION_LOG_DIR}/infection.json; refusing to report a verdict without a readable report."
    fi
    stats=""
    if ! stats="$(php -r '
        $raw = @file_get_contents($argv[1]);
        if ($raw === false) { exit(1); }
        $data = json_decode($raw, true);
        if (!is_array($data) || !isset($data["stats"]) || !is_array($data["stats"])) { exit(1); }
        $s = $data["stats"];
        $keys = ["totalMutantsCount", "killedCount", "killedByStaticAnalysisCount", "escapedCount", "timeOutCount", "errorCount", "syntaxErrorCount", "notCoveredCount", "skippedCount", "ignoredCount"];
        $values = [];
        foreach ($keys as $key) {
            $value = $s[$key] ?? null;
            if (!is_int($value) && !(is_string($value) && ctype_digit($value))) { exit(1); }
            if ((int) $value < 0) { exit(1); }
            $values[] = (int) $value;
        }
        echo implode("\t", $values), "\n";
    ' "$report")"; then
        refuse "Infection report ${MUTATION_LOG_DIR}/infection.json is unreadable or malformed; refusing to report a verdict."
    fi
    IFS=$'\t' read -r total killed_tests killed_static escaped timeout error_count syntax_error_count not_covered_count skipped_count ignored_count <<< "$stats"

    killed=$(( killed_tests + killed_static ))
    survived="$escaped"
    timeout="$timeout"
    errored="$error_count"
    syntax_errors="$syntax_error_count"
    not_covered="$not_covered_count"
    skipped="$skipped_count"
    ignored="$ignored_count"

    printf 'mutation counts: total=%s killed=%s survived=%s timeout=%s errored=%s syntax_errors=%s not_covered=%s skipped=%s ignored=%s\n' \
        "$total" "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" \
        "$not_covered" "$skipped" "$ignored"

    if [[ "$total" -eq 0 ]]; then
        read -r vacuous_classes vacuous_files <<< "$(mutation_source_counts)"
        mutation_vacuous_exit "$vacuous_classes" "$vacuous_files"
    fi

    if [[ "$timeout" -gt 0 ]]; then
        warn "warning: timeout=${timeout} mutant(s) classified timeout and excluded from the MSI numerator and denominator (timeout != killed) — timeouts are never counted as kills."
    fi

    msi_denom=$(( killed + survived + errored + syntax_errors + not_covered ))
    covered_denom=$(( killed + survived + errored + syntax_errors ))
    msi="$(awk -v k="$killed" -v d="$msi_denom" 'BEGIN { printf "%.2f", (d > 0 ? (100 * k / d) : 0) }')"
    covered_msi="$(awk -v k="$killed" -v d="$covered_denom" 'BEGIN { printf "%.2f", (d > 0 ? (100 * k / d) : 0) }')"

    if [[ "$covered_denom" -eq 0 ]]; then
        mutation_write_verdict FAIL "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi" real
        printf 'FAIL: MSI is undefined — no killed/survived mutants to judge (timeout=%s excluded, not_covered=%s); refusing to report a green mutation score.\n' "$timeout" "$not_covered" >&2
        exit 1
    fi

    threshold_failed=0
    reasons=""
    if awk -v measured="$msi" -v threshold="$MUTATION_MIN_MSI" 'BEGIN { exit !(measured + 0 < threshold + 0) }'; then
        threshold_failed=1
        reasons="MSI ${msi}% < MIN_MSI ${MUTATION_MIN_MSI}%"
    fi
    if awk -v measured="$covered_msi" -v threshold="$MUTATION_MIN_COVERED_MSI" 'BEGIN { exit !(measured + 0 < threshold + 0) }'; then
        threshold_failed=1
        if [[ -n "$reasons" ]]; then
            reasons="${reasons}; "
        fi
        reasons="${reasons}covered MSI ${covered_msi}% < MIN_COVERED_MSI ${MUTATION_MIN_COVERED_MSI}%"
    fi

    if [[ "$threshold_failed" -ne 0 ]]; then
        mutation_write_verdict FAIL "$killed" "$survived" "$timeout" "$errored" "$syntax_errors" "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi" real
        printf 'FAIL: mutation thresholds not met: %s (killed=%s survived=%s timeout=%s)\n' \
            "$reasons" "$killed" "$survived" "$timeout" >&2
        exit 1
    fi

    verdict_source="real"
    if [[ "$replay_enabled" -eq 1 ]]; then
        mutation_store_replay_cache "$replay_key" "$killed" "$survived" "$timeout" \
            "$errored" "$syntax_errors" "$not_covered" "$skipped" "$ignored" \
            "$msi" "$covered_msi"
    fi
    mutation_write_verdict PASS "$killed" "$survived" "$timeout" "$errored" \
        "$syntax_errors" "$not_covered" "$skipped" "$ignored" "$msi" "$covered_msi" \
        "$verdict_source"
    printf 'mutation: PASS killed=%s survived=%s timeout=%s msi=%s%% covered_msi=%s%%\n' \
        "$killed" "$survived" "$timeout" "$msi" "$covered_msi"
    exit 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
