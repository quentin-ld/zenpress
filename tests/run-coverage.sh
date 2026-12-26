#!/usr/bin/env bash
# Coverage driver — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# Runs the project PHPUnit suite with a coverage driver chosen per invocation
# (ported from the legacy harness `_coverage_driver` / `_coverage_ini`, wave
# W5.1), in the legacy order:
#   1. pcov loaded           -> driver.ini: pcov.enabled=1
#   2. xdebug loaded         -> driver.ini: xdebug.mode=coverage
#   3. xdebug loadable on demand -> driver.ini loads zend_extension=xdebug.so
#      for this invocation only; no image rebuild, no permanently loaded
#      debugger, coverage only where it was asked for
#   4. none                  -> fail with an actionable message
#
# The driver reaches PHP through PHP_INI_SCAN_DIR (a driver.ini appended to
# the existing scan directory), so it also propagates through the shebang of
# vendor/bin/phpunit and through tests/run-integration.sh's exec — direct -d
# flags could not. Reports go to .cache/coverage/ (clover) and stdout (text).
# The PHPUnit exit code propagates: a failing suite is a real failure; the
# coverage *ratio* itself never blocks (report class, ADR 0007).
#
# Anti-false-green (W8.4a-fix, gap C30): PHPUnit writes NO clover report when
# the configuration declares no coverage section ("No filter is configured,
# code coverage will not be processed"), and a green run without a report used
# to exit 0 — a false green on the artifact. Both clover arms now delete any
# stale report before the run and refuse named (non-zero exit) when the report
# is absent or empty afterwards, so a report that exists was produced by THIS
# run; a red suite still propagates its exact exit code. The --infection-xml
# arms are unchanged: their index.xml/junit.xml reports are validated by
# tests/mutation.sh before Infection ever runs.
#
# Usage: bash tests/run-coverage.sh [--suite unit|integration]
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 1
}

# Anti-false-green (gap C30): a green suite that produced no usable clover
# report is a false green — PHPUnit writes no report when the configuration
# declares no coverage section. Refuse named; never exit 0 without a report.
coverage_require_clover() {
    local config="$1" report=".cache/coverage/clover.xml"
    if [[ ! -f "$report" || -L "$report" ]]; then
        fail "PHPUnit exited 0 but produced no clover report at $report (config: $config) — the config may declare no coverage section (PHPUnit: 'No filter is configured, code coverage will not be processed'). A green run without a report is a false green; refusing."
    fi
    if [[ ! -s "$report" ]]; then
        fail "PHPUnit exited 0 but the clover report $report is empty (config: $config) — refusing a green run without a usable report (false green)."
    fi
}

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    fail "tests/run-coverage.sh must run inside the project DDEV container."
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

SUITE="unit"
CONFIG_OVERRIDE=""
INFECTION_XML_DIR=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --suite)
            [[ $# -ge 2 ]] || fail "--suite requires a value (unit or integration)"
            SUITE="$2"
            shift 2
            ;;
        --config)
            [[ $# -ge 2 ]] || fail "--config requires a path"
            CONFIG_OVERRIDE="$2"
            shift 2
            ;;
        --infection-xml)
            [[ $# -ge 2 ]] || fail "--infection-xml requires a directory"
            INFECTION_XML_DIR="$2"
            shift 2
            ;;
        *)
            fail "unknown arguments: $* (usage: tests/run-coverage.sh [--suite unit|integration] [--config <path>] [--infection-xml <dir>])"
            ;;
    esac
done
if [[ -n "$INFECTION_XML_DIR" ]]; then
    mkdir -p "$INFECTION_XML_DIR"
fi

php_has_module() {
    php -m 2>/dev/null | grep -iqx "$1"
}

INI_DIR="$ROOT/.cache/coverage"
mkdir -p "$INI_DIR"
DRIVER_INI="$INI_DIR/driver.ini"

# Driver detection, in the legacy order. The ini lines mirror the legacy
# _coverage_ini: naming an already-loaded extension again is an error, not a
# no-op, so the zend_extension line appears only in the on-demand arm.
if php_has_module pcov; then
    printf 'pcov.enabled=1\n' >"$DRIVER_INI"
    echo "coverage driver: pcov"
elif php_has_module xdebug; then
    printf 'xdebug.mode=coverage\nopcache.jit=disable\n' >"$DRIVER_INI"
    echo "coverage driver: xdebug (already loaded)"
elif php -d zend_extension=xdebug.so -m 2>/dev/null | grep -iqx xdebug; then
    printf 'zend_extension=xdebug.so\nxdebug.mode=coverage\nopcache.jit=disable\n' >"$DRIVER_INI"
    echo "coverage driver: xdebug (loaded for this invocation only)"
else
    fail "no coverage driver available. Neither pcov nor xdebug is loaded, and xdebug.so could not be loaded on demand. Install one in .ddev/web-build/Dockerfile, or run: ddev xdebug on"
fi

# Append the driver directory to the scan path PHP already uses, so the
# extensions loaded from there stay loaded (legacy _php_scan_dir semantics).
SCAN_DIR="$(php --ini 2>/dev/null | sed -n 's/^Scan for additional .ini files in: //p' | tr -d '\r\n')"
if [[ -n "$SCAN_DIR" && "$SCAN_DIR" != *"(none)"* ]]; then
    export PHP_INI_SCAN_DIR="$SCAN_DIR:$INI_DIR"
else
    export PHP_INI_SCAN_DIR="$INI_DIR"
fi

case "$SUITE" in
    unit)
        CONFIG=""
        if [[ -n "$CONFIG_OVERRIDE" ]]; then
            CONFIG="$CONFIG_OVERRIDE"
        else
            for candidate in .config/phpunit.xml.dist .config/phpunit.xml phpunit.xml.dist phpunit.xml; do
                [[ -f "$candidate" ]] && CONFIG="$candidate" && break
            done
        fi
        [[ -n "$CONFIG" ]] || fail "no PHPUnit config found (looked for .config/phpunit.xml.dist, .config/phpunit.xml, phpunit.xml.dist, phpunit.xml)"
        [[ -f "$CONFIG" && ! -L "$CONFIG" ]] \
            || fail "PHPUnit config $CONFIG is missing or not a regular file (symlink refused)"
        [[ -x vendor/bin/phpunit ]] \
            || fail "vendor/bin/phpunit not found (run composer install; floor: phpunit/phpunit ^9.6)"
        if [[ -n "$INFECTION_XML_DIR" ]]; then
            echo "coverage: suite=unit config=$CONFIG report=$INFECTION_XML_DIR (infection xml+junit)"
            exec vendor/bin/phpunit --configuration="$CONFIG" \
                --coverage-xml="$INFECTION_XML_DIR" \
                --log-junit="$INFECTION_XML_DIR/junit.xml"
        fi
        echo "coverage: suite=unit config=$CONFIG report=.cache/coverage/clover.xml"
        # Drop any stale report first: a report present afterwards was
        # produced by THIS run (anti-false-green, gap C30).
        rm -f .cache/coverage/clover.xml
        coverage_run_rc=0
        vendor/bin/phpunit --configuration="$CONFIG" \
            --coverage-text \
            --coverage-clover=.cache/coverage/clover.xml || coverage_run_rc=$?
        if [[ "$coverage_run_rc" -ne 0 ]]; then
            # A red suite is a real failure: propagate its exact exit code.
            exit "$coverage_run_rc"
        fi
        coverage_require_clover "$CONFIG"
        ;;
    integration)
        # The integration arm reuses tests/run-integration.sh so the env
        # validation, cache checks and bootstrap guards stay the runner's own
        # (never a weaker re-implementation here). The runner defaults to
        # --no-coverage; WP_HARNESS_PHPUNIT_NO_COVERAGE set-but-empty opts out,
        # and the report flags ride through its "$@" forward. The driver ini
        # reaches phpunit through PHP_INI_SCAN_DIR across the exec.
        [[ -f tests/run-integration.sh ]] \
            || fail "tests/run-integration.sh missing (harness update not applied?)"
        if [[ -n "$CONFIG_OVERRIDE" && "$CONFIG_OVERRIDE" != ".config/phpunit.integration.xml.dist" ]]; then
            fail "explicit integration config '$CONFIG_OVERRIDE' is not the managed runner config .config/phpunit.integration.xml.dist"
        fi
        if [[ -n "$INFECTION_XML_DIR" ]]; then
            echo "coverage: suite=integration report=$INFECTION_XML_DIR (via tests/run-integration.sh)"
            WP_HARNESS_PHPUNIT_NO_COVERAGE= \
                bash tests/run-integration.sh \
                --coverage-xml="$INFECTION_XML_DIR" \
                --log-junit="$INFECTION_XML_DIR/junit.xml"
            exit $?
        fi
        echo "coverage: suite=integration report=.cache/coverage/clover.xml (via tests/run-integration.sh)"
        rm -f .cache/coverage/clover.xml
        coverage_run_rc=0
        WP_HARNESS_PHPUNIT_NO_COVERAGE= \
            bash tests/run-integration.sh \
            --coverage-text \
            --coverage-clover=.cache/coverage/clover.xml || coverage_run_rc=$?
        if [[ "$coverage_run_rc" -ne 0 ]]; then
            exit "$coverage_run_rc"
        fi
        coverage_require_clover ".config/phpunit.integration.xml.dist"
        ;;
    *)
        fail "unknown coverage suite: $SUITE (expected unit or integration)"
        ;;
esac
