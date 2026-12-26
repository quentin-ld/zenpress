#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 1
}

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    fail "tests/run-integration.sh must run inside the project DDEV container."
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
readonly ROOT
cd "$ROOT"

ENV_FILE="$ROOT/.config/wp-tests.env"
readonly ENV_FILE
[[ -f $ENV_FILE && ! -L $ENV_FILE ]] || fail "Missing or non-regular .config/wp-tests.env; copy .config/wp-tests-env.example and configure the test database."

for command_name in php wp realpath find; do
    command -v "$command_name" > /dev/null 2>&1 || fail "$command_name is required."
done
BOOTSTRAP="$ROOT/tests/bootstrap.php"
[[ -f $BOOTSTRAP && ! -L $BOOTSTRAP ]] || fail 'tests/bootstrap.php is required for shared validation.'

TEST_LIB_KNOBS=(
    WP_TESTS_SKIP_INSTALL
    WP_MULTISITE
    WP_TESTS_MULTISITE
    WP_TESTS_SKIP_UPLOADS_CONSTANT
    WP_TESTS_UPLOADS_RUN_ID
    GITHUB_EVENT_NAME
    GITHUB_REF
)

# Refuse persistent overrides and active shell syntax before sourcing the file.
php -n -r '
    require $argv[1];
    try {
        wp_harness_test_env_file_policy($argv[2]);
    } catch (Throwable $exception) {
        file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
        exit(1);
    }
' "$BOOTSTRAP" "$ROOT"

set -a
# shellcheck disable=SC1091
. "$ENV_FILE"
set +a

for name in "${TEST_LIB_KNOBS[@]}"; do
    if [[ -v $name ]]; then
        echo "Warning: unsetting per-invocation $name for deterministic integration tests." >&2
        unset "$name"
    fi
done
if [[ -v WP_HARNESS_ALLOW_WP_VERSION_MISMATCH ]]; then
    [[ ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == '' || ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == 'false' || ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == 'true' ]] \
        || fail 'WP_HARNESS_ALLOW_WP_VERSION_MISMATCH must be exactly true when used per invocation.'
fi
unset WP_HARNESS_VALIDATE_ONLY
if [[ -v WP_HARNESS_EXPECTED_VERSION ]]; then
    echo 'Warning: unsetting installer-only WP_HARNESS_EXPECTED_VERSION in the integration runner.' >&2
    unset WP_HARNESS_EXPECTED_VERSION
fi

CACHE_LEXICAL="$ROOT/.cache/wp-tests"
[[ ! -L $ROOT/.cache && ! -L $CACHE_LEXICAL ]] || fail '.cache and .cache/wp-tests must not be symbolic links.'
CACHE_ROOT="$(realpath -m -- "$CACHE_LEXICAL")"
[[ -d $CACHE_ROOT && ! -L $CACHE_ROOT ]] || fail 'The test cache is absent; run tests/install-wp-tests.sh first. This runner never creates it.'
[[ "$(realpath "$CACHE_ROOT")" == "$CACHE_ROOT" ]] || fail 'The test cache root must be canonical.'

normalize_cache_path() {
    local name="$1"
    local value="$2"
    if [[ -z "$value" || "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
        echo "$name must be a non-empty single-line path in .config/wp-tests.env." >&2
        return 1
    fi
    if [[ "$value" != /* ]]; then
        value="$ROOT/$value"
    fi
    if ! value="$(realpath -m -- "$value")"; then
        echo "Unable to canonicalize $name." >&2
        return 1
    fi
    case "$value" in
        "$CACHE_ROOT"/*) ;;
        *)
            echo "$name must stay inside $CACHE_ROOT (received: $value)." >&2
            return 1
            ;;
    esac
    [[ -d $value && ! -L $value && "$(realpath "$value")" == "$value" ]] || {
        echo "$name must name an existing canonical real directory." >&2
        return 1
    }
    printf '%s' "$value"
}

TMPDIR="$(normalize_cache_path TMPDIR "${TMPDIR:-}")"
WP_TESTS_DIR="$(normalize_cache_path WP_TESTS_DIR "${WP_TESTS_DIR:-}")"
WP_CORE_DIR="$(normalize_cache_path WP_CORE_DIR "${WP_CORE_DIR:-}")"

paths=("$TMPDIR" "$WP_TESTS_DIR" "$WP_CORE_DIR")
for ((i = 0; i < 3; i++)); do
    for ((j = i + 1; j < 3; j++)); do
        [[ "${paths[i]}" != "${paths[j]}" && "${paths[i]}" != "${paths[j]}"/* && "${paths[j]}" != "${paths[i]}"/* ]] \
            || fail 'TMPDIR, WP_TESTS_DIR and WP_CORE_DIR must be pairwise disjoint canonical paths.'
    done
done

found="$(find "$CACHE_ROOT" -mindepth 1 \( -type l -o \( ! -type f ! -type d \) \) -print -quit)"
[[ -z $found ]] || fail "Symbolic links and special files are not allowed anywhere inside $CACHE_ROOT: $found"
export TMPDIR WP_TESTS_DIR WP_CORE_DIR

# The runner queries the site itself. The bootstrap independently repeats the
# query and all pair/config checks in both validation-only and PHPUnit modes.
SITE_ROOT="$(realpath -m -- "$ROOT/../../..")"
if ! SITE_RAW="$(wp core version --path="$SITE_ROOT")"; then
    fail 'Unable to query wp core version for the actual site.'
fi
SITE_VERSION="$(php -n -r '
    require $argv[1];
    try {
        echo wp_harness_test_canonical_version($argv[2]);
    } catch (Throwable $exception) {
        file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
        exit(1);
    }
' "$BOOTSTRAP" "$SITE_RAW")" || fail 'The actual site did not report one supported tagged WordPress version.'

php -n "$BOOTSTRAP" --validate-only
# Coverage is opt-in: the runner defaults to --no-coverage. Callers such as
# tests/run-coverage.sh --suite integration set WP_HARNESS_PHPUNIT_NO_COVERAGE
# (set-but-empty opts out; the ${VAR-default} form without colon only defaults
# when the variable is UNSET) and pass the report flags through "$@". The
# coverage driver reaches phpunit through PHP_INI_SCAN_DIR across this exec.
exec vendor/bin/phpunit -c .config/phpunit.integration.xml.dist ${WP_HARNESS_PHPUNIT_NO_COVERAGE---no-coverage} "$@"
