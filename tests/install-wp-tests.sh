#!/usr/bin/env bash

# Install matching WordPress core and test-suite files inside the project's
# confined .cache/wp-tests directory. This project-owned copy is not overwritten
# by the factory.
#
# Origin: https://raw.githubusercontent.com/wp-cli/scaffold-command/master/templates/install-wp-tests.sh

# A host PHP installation may export LD_LIBRARY_PATH for its own PHP, and that
# breaks the system curl with "undefined symbol: curl_global_trace".
unset LD_LIBRARY_PATH
set -euo pipefail

RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[0;33m"
CYAN="\033[0;36m"
RESET="\033[0m"

fail() {
	echo -e "${RED}Error: $*${RESET}" >&2
	exit 1
}

if [ "$#" -lt 3 ] || [ "$#" -gt 6 ]; then
	echo -e "${YELLOW}Usage:${RESET} $0 <db-name> <db-user> <db-pass> [db-host] [wp-version|latest] [skip-database-creation true|false]" >&2
	echo -e "${YELLOW}Omit wp-version to use the actual site version. Existing caches are never upgraded in place.${RESET}" >&2
	exit 1
fi

DB_NAME=$1
DB_USER=$2
DB_PASS=$3
DB_HOST=${4-localhost}
REQUESTED_VERSION=${5-}
VERSION_WAS_EXPLICIT=false
if [ "$#" -ge 5 ]; then
	VERSION_WAS_EXPLICIT=true
fi
SKIP_DB_CREATE=${6-false}

[[ $DB_NAME =~ ^[A-Za-z0-9_]+$ ]] || fail 'DB_NAME must match [A-Za-z0-9_]+ so it cannot become a client option.'
[[ $SKIP_DB_CREATE == 'true' || $SKIP_DB_CREATE == 'false' ]] || fail 'skip-database-creation must be exactly true or false.'
for value in "$DB_USER" "$DB_PASS" "$DB_HOST" "$REQUESTED_VERSION"; do
	if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
		fail 'Credentials, host and version must be single-line values.'
	fi
done
[[ -n $DB_HOST ]] || fail 'DB_HOST must not be empty.'

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" || exit 1
BOOTSTRAP="$PROJECT_ROOT/tests/bootstrap.php"
[[ -f $BOOTSTRAP && ! -L $BOOTSTRAP ]] || fail 'tests/bootstrap.php is required for shared validation.'
for command_name in php wp realpath tar find mktemp; do
	command -v "$command_name" > /dev/null 2>&1 || fail "$command_name is required."
done
SITE_ROOT="$(realpath -m -- "$PROJECT_ROOT/../../..")" || exit 1

# Refuse persistent overrides before sourcing or executing any test tooling.
TEST_LIB_KNOBS=(
	WP_TESTS_SKIP_INSTALL
	WP_MULTISITE
	WP_TESTS_MULTISITE
	WP_TESTS_SKIP_UPLOADS_CONSTANT
	WP_TESTS_UPLOADS_RUN_ID
	GITHUB_EVENT_NAME
	GITHUB_REF
)
assert_env_file_policy() {
	php -n -r '
		require $argv[1];
		try {
			wp_harness_test_env_file_policy($argv[2]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$PROJECT_ROOT"
}

sanitize_invocation_environment() {
	local name
	for name in "${TEST_LIB_KNOBS[@]}"; do
		if [[ -v $name ]]; then
			echo -e "${YELLOW}Warning: unsetting per-invocation $name for deterministic integration tests.${RESET}" >&2
			unset "$name"
		fi
	done
	if [[ -v WP_HARNESS_ALLOW_WP_VERSION_MISMATCH ]]; then
		[[ ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == '' || ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == 'false' || ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH} == 'true' ]] \
			|| fail 'WP_HARNESS_ALLOW_WP_VERSION_MISMATCH must be exactly true when used per invocation.'
	fi
}

assert_env_file_policy
sanitize_invocation_environment

# All canonicalizers and artifact checks are shared with the runner/bootstrap.
canonical_version() {
	php -n -r '
		require $argv[1];
		try {
			echo wp_harness_test_canonical_version($argv[2]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$1"
}

develop_ref() {
	php -n -r '
		require $argv[1];
		try {
			echo wp_harness_test_develop_ref($argv[2]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$1"
}

query_site_version() {
	local raw
	if ! raw="$(wp core version --path="$SITE_ROOT")"; then
		fail 'Unable to query wp core version for the actual site.'
	fi
	canonical_version "$raw" || fail 'The actual site did not report one supported tagged WordPress version.'
}

SITE_VERSION="$(query_site_version)" || exit 1

if ! command -v realpath > /dev/null 2>&1; then
	fail 'realpath is required to confine test-cache paths.'
fi
CACHE_LEXICAL="$PROJECT_ROOT/.cache/wp-tests"
if [[ -L "$PROJECT_ROOT/.cache" || -L "$CACHE_LEXICAL" ]]; then
	fail '.cache and .cache/wp-tests must not be symbolic links.'
fi
CACHE_ROOT="$(realpath -m -- "$CACHE_LEXICAL")" || exit 1

normalize_cache_path() {
	local name="$1"
	local value="$2"
	if [[ -z "$value" || "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
		echo -e "${RED}Error: $name must be a non-empty single-line path.${RESET}" >&2
		return 1
	fi
	if [[ "$value" != /* ]]; then
		value="$PROJECT_ROOT/$value"
	fi
	if ! value="$(realpath -m -- "$value")"; then
		echo -e "${RED}Error: Unable to canonicalize $name.${RESET}" >&2
		return 1
	fi
	case "$value" in
		"$CACHE_ROOT"/*) ;;
		*)
			echo -e "${RED}Error: $name must stay inside $CACHE_ROOT (received: $value).${RESET}" >&2
			return 1
			;;
	esac
	printf '%s' "$value"
}

validate_disjoint_paths() {
	local -a paths=("$TMPDIR" "$WP_TESTS_DIR" "$WP_CORE_DIR")
	local i j
	for ((i = 0; i < 3; i++)); do
		for ((j = i + 1; j < 3; j++)); do
			if [[ "${paths[i]}" == "${paths[j]}" || "${paths[i]}" == "${paths[j]}"/* || "${paths[j]}" == "${paths[i]}"/* ]]; then
				echo -e "${RED}Error: TMPDIR, WP_TESTS_DIR and WP_CORE_DIR must be pairwise disjoint canonical paths.${RESET}" >&2
				return 1
			fi
		done
	done
}

assert_cache_entries() {
	local found
	if [[ -e "$CACHE_ROOT" && ! -d "$CACHE_ROOT" ]]; then
		echo -e "${RED}Error: $CACHE_ROOT exists but is not a directory.${RESET}" >&2
		return 1
	fi
	if [[ -d "$CACHE_ROOT" ]]; then
		if ! found="$(find "$CACHE_ROOT" -mindepth 1 \( -type l -o \( ! -type f ! -type d \) \) -print -quit)"; then
			echo -e "${RED}Error: Unable to inspect $CACHE_ROOT for links and special files.${RESET}" >&2
			return 1
		fi
		if [[ -n "$found" ]]; then
			echo -e "${RED}Error: Symbolic links and special files are not allowed anywhere inside $CACHE_ROOT: $found${RESET}" >&2
			return 1
		fi
	fi
}

TMPDIR="$(normalize_cache_path TMPDIR "${TMPDIR-$CACHE_ROOT/tmp}")" || exit 1
WP_TESTS_DIR="$(normalize_cache_path WP_TESTS_DIR "${WP_TESTS_DIR-$CACHE_ROOT/wordpress-tests-lib}")" || exit 1
WP_CORE_DIR="$(normalize_cache_path WP_CORE_DIR "${WP_CORE_DIR-$CACHE_ROOT/wordpress}")" || exit 1
validate_disjoint_paths || exit 1
assert_cache_entries || exit 1
export TMPDIR WP_TESTS_DIR WP_CORE_DIR

cache_fingerprint() {
	php -n -r '
		require $argv[1];
		try {
			echo wp_harness_test_cache_fingerprint($argv[2]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$CACHE_ROOT"
}

validate_install_artifacts() {
	php -n -r '
		require $argv[1];
		try {
			wp_harness_test_validate_install($argv[2], $argv[3]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$PROJECT_ROOT" "$RESOLVED_VERSION"
}

validate_config_file() {
	php -n -r '
		require $argv[1];
		try {
			wp_harness_test_config_abspath($argv[2], $argv[3]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$1" "$WP_CORE_DIR"
}

validate_archive() {
	php -n -r '
		require $argv[1];
		try {
			wp_harness_test_validate_archive($argv[2], $argv[3], $argv[4]);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", $exception->getMessage() . "\n", FILE_APPEND);
			exit(1);
		}
	' "$BOOTSTRAP" "$1" "$2" "$3"
}

fetch_url() {
	local url="$1"
	if command -v curl > /dev/null 2>&1; then
		curl --fail --location --silent --show-error -- "$url"
	elif command -v wget > /dev/null 2>&1; then
		wget -q -O - -- "$url"
	else
		fail 'Neither curl nor wget is installed.'
	fi
}

download() {
	local url="$1"
	local raw_destination="$2"
	local parent name destination temporary
	[[ "$raw_destination" == /* ]] || fail 'Download destination must be absolute.'
	parent="$(realpath -m -- "${raw_destination%/*}")" || return 1
	case "$parent" in
		"$CACHE_ROOT"|"$CACHE_ROOT"/*) ;;
		*) fail 'Download parent must stay inside the test cache.' ;;
	esac
	[[ -d $parent && ! -L $parent ]] || fail 'Download parent must be an existing real directory.'
	[[ "$(realpath "$parent")" == "$parent" ]] || fail 'Download parent must be canonical and contain no symlink.'
	name="${raw_destination##*/}"
	if [[ -z "$name" || "$name" == '.' || "$name" == '..' || "$name" == *$'\n'* || "$name" == *$'\r'* ]]; then
		fail 'Invalid download filename.'
	fi
	destination="$parent/$name"
	[[ ! -e $destination && ! -L $destination ]] || fail "Download destination already exists: $destination"
	temporary="$(mktemp "$parent/.wp-download.XXXXXXXX")" || return 1
	if ! fetch_url "$url" > "$temporary" || [[ ! -s $temporary ]]; then
		rm -f -- "$temporary"
		fail "Download failed or returned an empty response: $url"
	fi
	if ! mv -fT -- "$temporary" "$destination"; then
		rm -f -- "$temporary"
		fail "Unable to atomically install download: $destination"
	fi
}

parse_api_version() {
	php -n -r '
		require $argv[1];
		try {
			$data = json_decode(stream_get_contents(STDIN), true);
			if (JSON_ERROR_NONE !== json_last_error() || !is_array($data)) {
				throw new RuntimeException("invalid JSON");
			}
			if (array_key_exists("offers", $data)) {
				if (!is_array($data["offers"]) || array() === $data["offers"]) {
					throw new RuntimeException("invalid offers");
				}
				$offers = $data["offers"];
			} elseif (isset($data["version"])) {
				$offers = array($data);
			} else {
				throw new RuntimeException("missing offers");
			}
			$versions = array();
			foreach ($offers as $offer) {
				if (!is_array($offer) || !isset($offer["version"]) || !is_string($offer["version"])) {
					throw new RuntimeException("invalid offer");
				}
				$canonical = wp_harness_test_canonical_version($offer["version"]);
				$versions[$canonical] = true;
			}
			if (1 !== count($versions)) {
				throw new RuntimeException("ambiguous versions");
			}
			echo (string) array_key_first($versions);
		} catch (Wp_Harness_Test_Prerelease_Refused $exception) {
			file_put_contents("php://stderr", wp_harness_test_prerelease_refusal_message() . "\n", FILE_APPEND);
			exit(1);
		} catch (Throwable $exception) {
			file_put_contents("php://stderr", "Invalid or ambiguous WordPress version API response.\n", FILE_APPEND);
			exit(1);
		}
	' "$1"
}

resolve_requested_version() {
	local resolved
	if [[ $VERSION_WAS_EXPLICIT == false ]]; then
		resolved="$SITE_VERSION"
	elif [[ $REQUESTED_VERSION == 'latest' ]]; then
		local response api_version
		response="$(fetch_url 'https://api.wordpress.org/core/version-check/1.7/')" || fail 'Unable to query the WordPress version API.'
		api_version="$(printf '%s' "$response" | parse_api_version "$BOOTSTRAP")" || fail 'Unable to parse the WordPress version API response.'
		resolved="$(canonical_version "$api_version")" || fail 'The WordPress version API returned an unsupported version.'
	else
		[[ -n $REQUESTED_VERSION ]] || fail 'Explicit wp-version must not be empty; omit it to use the site version.'
		resolved="$(canonical_version "$REQUESTED_VERSION")" || exit 1
	fi
	if [[ $resolved != "$SITE_VERSION" && ${WP_HARNESS_ALLOW_WP_VERSION_MISMATCH-false} != 'true' ]]; then
		fail "Requested version $resolved does not match site version $SITE_VERSION. Use the site version or set WP_HARNESS_ALLOW_WP_VERSION_MISMATCH=true for this invocation only."
	fi
	RESOLVED_VERSION=$resolved
	WP_DEVELOP_REF="$(develop_ref "$RESOLVED_VERSION")" || fail 'Unable to derive the immutable wordpress-develop ref.'
	WP_CORE_ARCHIVE_URL="https://wordpress.org/wordpress-$RESOLVED_VERSION.tar.gz"
	WP_TESTS_ARCHIVE_URL="https://github.com/WordPress/wordpress-develop/archive/refs/tags/$WP_DEVELOP_REF.tar.gz"
	WP_CONFIG_URL="https://raw.githubusercontent.com/WordPress/wordpress-develop/$WP_DEVELOP_REF/wp-tests-config-sample.php"
	WP_DEVELOP_ROOT="wordpress-develop-$WP_DEVELOP_REF"
}

CACHE_STATE=FRESH
INITIAL_FINGERPRINT=''
EXISTING_VERSION=''
if [[ -d $CACHE_ROOT ]]; then
	first_entry="$(find "$CACHE_ROOT" -mindepth 1 -print -quit)" || exit 1
	if [[ -n $first_entry ]]; then
		CACHE_STATE=EXISTING
		INITIAL_FINGERPRINT="$(cache_fingerprint)" || exit 1
		if ! validation_output="$(env -u WP_HARNESS_EXPECTED_VERSION php -n "$BOOTSTRAP" --validate-only 2>&1)"; then
			printf '%s\n' "$validation_output" >&2
			fail 'Existing cache is INVALID; no download, deletion, directory creation or database change was performed.'
		fi
		IFS= read -r EXISTING_VERSION < "$WP_CORE_DIR/.wp-harness-version" || fail 'Unable to read the validated core stamp.'
	fi
elif [[ -e $CACHE_ROOT || -L $CACHE_ROOT ]]; then
	fail 'Cache root exists but is not a real directory.'
fi

resolve_requested_version

if [[ $CACHE_STATE == EXISTING ]]; then
	[[ $RESOLVED_VERSION == "$EXISTING_VERSION" ]] \
		|| fail "Requested version $RESOLVED_VERSION does not match existing VALID pair $EXISTING_VERSION; use a fresh empty cache for another version."
	current_fingerprint="$(cache_fingerprint)" || exit 1
	[[ $current_fingerprint == "$INITIAL_FINGERPRINT" ]] || fail 'Cache changed during validation; refusing the VALID skip.'
	echo -e "${CYAN}WordPress core and test suite $RESOLVED_VERSION are already VALID.${RESET}"
else
	echo -e "${CYAN}Installing WordPress core and test suite $RESOLVED_VERSION in a fresh cache...${RESET}"
	mkdir -p -- "$TMPDIR" "$WP_CORE_DIR" "$WP_TESTS_DIR" || exit 1

	CORE_ARCHIVE="$TMPDIR/wordpress.tar.gz"
	TESTS_ARCHIVE="$TMPDIR/wordpress-develop.tar.gz"
	CONFIG_SAMPLE="$TMPDIR/wp-tests-config-sample.php"
	download "$WP_CORE_ARCHIVE_URL" "$CORE_ARCHIVE"
	validate_archive "$CORE_ARCHIVE" wordpress core
	tar -xzf "$CORE_ARCHIVE" -C "$WP_CORE_DIR" --strip-components=1 --no-same-owner --no-same-permissions

	download "$WP_TESTS_ARCHIVE_URL" "$TESTS_ARCHIVE"
	validate_archive "$TESTS_ARCHIVE" "$WP_DEVELOP_ROOT" tests
	tar -xzf "$TESTS_ARCHIVE" -C "$WP_TESTS_DIR" --strip-components=3 --no-same-owner --no-same-permissions \
		"$WP_DEVELOP_ROOT/tests/phpunit/includes" "$WP_DEVELOP_ROOT/tests/phpunit/data"

	download "$WP_CONFIG_URL" "$CONFIG_SAMPLE"
	grep -F -q 'youremptytestdbnamehere' "$CONFIG_SAMPLE" || fail 'Test config sample lacks the DB_NAME placeholder.'
	grep -F -q 'yourusernamehere' "$CONFIG_SAMPLE" || fail 'Test config sample lacks the DB_USER placeholder.'
	grep -F -q 'yourpasswordhere' "$CONFIG_SAMPLE" || fail 'Test config sample lacks the DB_PASSWORD placeholder.'
	grep -F -q 'localhost' "$CONFIG_SAMPLE" || fail 'Test config sample lacks the DB_HOST placeholder.'
	if ! grep -F -q "dirname( __FILE__ ) . '/src/'" "$CONFIG_SAMPLE" && ! grep -F -q "__DIR__ . '/src/'" "$CONFIG_SAMPLE"; then
		fail 'Test config sample lacks the expected dynamic ABSPATH placeholder.'
	fi

	php_single_quoted() {
		local value="$1"
		if [[ "$value" == *$'\n'* || "$value" == *$'\r'* ]]; then
			fail 'Credentials and paths must not contain newlines.'
		fi
		value=${value//\\/\\\\}
		value=${value//\'/\\\'}
		printf '%s' "$value"
	}
	sed_replacement() {
		local value="$1"
		value=${value//\\/\\\\}
		value=${value//&/\\&}
		value=${value//|/\\|}
		printf '%s' "$value"
	}
	config_replacement() {
		local php_escaped
		php_escaped="$(php_single_quoted "$1")" || return 1
		sed_replacement "$php_escaped"
	}

	core_replacement="$(config_replacement "$WP_CORE_DIR/")"
	db_name_replacement="$(config_replacement "$DB_NAME")"
	db_user_replacement="$(config_replacement "$DB_USER")"
	db_pass_replacement="$(config_replacement "$DB_PASS")"
	db_host_replacement="$(config_replacement "$DB_HOST")"
	CONFIG_TEMP=''
	cleanup_config_temp() {
		local status=$?
		trap - EXIT
		[[ -z $CONFIG_TEMP ]] || rm -f -- "$CONFIG_TEMP"
		exit "$status"
	}
	trap cleanup_config_temp EXIT
	CONFIG_TEMP="$(mktemp "$WP_TESTS_DIR/.wp-tests-config.XXXXXXXX")"
	sed \
		-e "s|dirname( __FILE__ ) . '/src/'|'${core_replacement}'|" \
		-e "s|__DIR__ . '/src/'|'${core_replacement}'|" \
		-e "s|youremptytestdbnamehere|${db_name_replacement}|" \
		-e "s|yourusernamehere|${db_user_replacement}|" \
		-e "s|yourpasswordhere|${db_pass_replacement}|" \
		-e "s|localhost|${db_host_replacement}|" \
		"$CONFIG_SAMPLE" > "$CONFIG_TEMP"
	validate_config_file "$CONFIG_TEMP"
	CONFIG_FILE="$WP_TESTS_DIR/wp-tests-config.php"
	[[ ! -e $CONFIG_FILE && ! -L $CONFIG_FILE ]] || fail "Refusing to overwrite existing config: $CONFIG_FILE"
	ln -- "$CONFIG_TEMP" "$CONFIG_FILE"
	rm -f -- "$CONFIG_TEMP"
	CONFIG_TEMP=''
	trap - EXIT
	rm -f -- "$CORE_ARCHIVE" "$TESTS_ARCHIVE" "$CONFIG_SAMPLE"

	# All install writes are complete. Capture before read-only artifact
	# validation and recompute afterwards, before any stamp temp file exists.
	POST_INSTALL_FINGERPRINT="$(cache_fingerprint)" || exit 1
	validate_install_artifacts
	PRE_STAMP_FINGERPRINT="$(cache_fingerprint)" || exit 1
	[[ $PRE_STAMP_FINGERPRINT == "$POST_INSTALL_FINGERPRINT" ]] || fail 'Cache changed during artifact validation; refusing to write version stamps.'

	STAMP_CORE_TEMP=''
	STAMP_TESTS_TEMP=''
	CORE_STAMP_CREATED=false
	TESTS_STAMP_CREATED=false
	STAMPS_COMMITTED=false
	cleanup_failed_fresh_install() {
		local status=$?
		trap - EXIT
		if [[ $status -ne 0 && $STAMPS_COMMITTED == false ]]; then
			[[ -z $STAMP_CORE_TEMP ]] || rm -f -- "$STAMP_CORE_TEMP"
			[[ -z $STAMP_TESTS_TEMP ]] || rm -f -- "$STAMP_TESTS_TEMP"
			[[ $CORE_STAMP_CREATED == false ]] || rm -f -- "$WP_CORE_DIR/.wp-harness-version"
			[[ $TESTS_STAMP_CREATED == false ]] || rm -f -- "$WP_TESTS_DIR/.wp-harness-version"
		fi
		exit "$status"
	}
	trap cleanup_failed_fresh_install EXIT

	STAMP_CORE_TEMP="$(mktemp "$WP_CORE_DIR/.wp-harness-version.tmp.XXXXXXXX")"
	STAMP_TESTS_TEMP="$(mktemp "$WP_TESTS_DIR/.wp-harness-version.tmp.XXXXXXXX")"
	printf '%s\n' "$RESOLVED_VERSION" > "$STAMP_CORE_TEMP"
	printf '%s\n' "$RESOLVED_VERSION" > "$STAMP_TESTS_TEMP"
	chmod 0644 "$STAMP_CORE_TEMP" "$STAMP_TESTS_TEMP"

	[[ ! -e $WP_CORE_DIR/.wp-harness-version && ! -L $WP_CORE_DIR/.wp-harness-version ]] || fail 'Core stamp appeared concurrently; refusing to overwrite it.'
	ln -- "$STAMP_CORE_TEMP" "$WP_CORE_DIR/.wp-harness-version"
	CORE_STAMP_CREATED=true
	rm -f -- "$STAMP_CORE_TEMP"
	STAMP_CORE_TEMP=''
	[[ ! -e $WP_TESTS_DIR/.wp-harness-version && ! -L $WP_TESTS_DIR/.wp-harness-version ]] || fail 'Test-suite stamp appeared concurrently; refusing to overwrite it.'
	ln -- "$STAMP_TESTS_TEMP" "$WP_TESTS_DIR/.wp-harness-version"
	TESTS_STAMP_CREATED=true
	rm -f -- "$STAMP_TESTS_TEMP"
	STAMP_TESTS_TEMP=''

	if ! WP_HARNESS_EXPECTED_VERSION="$RESOLVED_VERSION" php -n "$BOOTSTRAP" --validate-only; then
		fail 'Freshly stamped pair did not validate; transactional stamps were removed.'
	fi
	STAMPS_COMMITTED=true
	trap - EXIT
	echo -e "${GREEN}WordPress core and test suite $RESOLVED_VERSION installed and stamped successfully.${RESET}"
fi

db_admin() {
	local action="$1"
	shift
	if command -v mariadb-admin > /dev/null 2>&1; then
		mariadb-admin "$action" "$@" || {
			echo -e "${RED}Error: database client $action failed.${RESET}" >&2
			return 1
		}
	else
		mysqladmin "$action" "$@" || {
			echo -e "${RED}Error: database client $action failed.${RESET}" >&2
			return 1
		}
	fi
}

create_db() {
	db_admin create "$DB_NAME" --user="$DB_USER" --password="$DB_PASS" "${EXTRA[@]}"
}

recreate_db() {
	local answer="${1,,}"
	if [[ $answer == 'y' || $answer == 'yes' ]]; then
		echo -e "${CYAN}Recreating the database ($DB_NAME)...${RESET}"
		db_admin drop "$DB_NAME" -f --user="$DB_USER" --password="$DB_PASS" "${EXTRA[@]}" || return 1
		create_db || return 1
		echo -e "${GREEN}Database ($DB_NAME) recreated.${RESET}"
	else
		echo -e "${YELLOW}Leaving the existing database ($DB_NAME) in place.${RESET}"
	fi
}

install_db() {
	if [ "$SKIP_DB_CREATE" = "true" ]; then
		echo -e "${YELLOW}Skipping database creation.${RESET}"
		return 0
	fi
	local -a PARTS=()
	local -a EXTRA=()
	IFS=':' read -r -a PARTS <<< "$DB_HOST"
	local DB_HOSTNAME=${PARTS[0]-}
	local DB_SOCK_OR_PORT=${PARTS[1]-}
	if [[ -n "$DB_HOSTNAME" ]]; then
		if [[ $DB_SOCK_OR_PORT =~ ^[0-9]+$ ]]; then
			EXTRA+=(--host="$DB_HOSTNAME" --port="$DB_SOCK_OR_PORT" --protocol=tcp)
		elif [[ -n "$DB_SOCK_OR_PORT" ]]; then
			EXTRA+=(--socket="$DB_SOCK_OR_PORT")
		else
			EXTRA+=(--host="$DB_HOSTNAME" --protocol=tcp)
		fi
	fi
	if command -v mariadb > /dev/null 2>&1; then
		local DB_CLIENT='mariadb'
	else
		local DB_CLIENT='mysql'
	fi
	local databases
	if ! databases="$("$DB_CLIENT" --user="$DB_USER" --password="$DB_PASS" "${EXTRA[@]}" --execute='show databases;')"; then
		echo -e "${RED}Error: unable to query databases; refusing to infer absence or create/drop anything.${RESET}" >&2
		return 1
	fi
	local grep_status=0
	if grep -q -F -x -- "$DB_NAME" <<< "$databases"; then
		grep_status=0
	else
		grep_status=$?
	fi
	if [[ $grep_status -gt 1 ]]; then
		echo -e "${RED}Error: unable to inspect the database list.${RESET}" >&2
		return 1
	fi
	if [[ $grep_status -eq 0 ]]; then
		echo -e "${YELLOW}Reinstalling will delete the existing test database ($DB_NAME)${RESET}"
		local DELETE_EXISTING_DB=''
		if ! read -r -p 'Are you sure you want to proceed? [y/N]: ' DELETE_EXISTING_DB; then
			echo -e "${RED}Error: confirmation input is required before dropping an existing test database.${RESET}" >&2
			return 1
		fi
		recreate_db "$DELETE_EXISTING_DB" || return 1
	else
		echo -e "${CYAN}Creating database ($DB_NAME)...${RESET}"
		create_db || return 1
		echo -e "${GREEN}Database ($DB_NAME) created.${RESET}"
	fi
}

if ! install_db; then
	fail 'Database setup failed. File-pair validation and database readiness are separate; no database-ready claim is made.'
fi
echo -e "${GREEN}Done.${RESET}"
