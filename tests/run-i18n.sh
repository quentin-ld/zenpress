#!/usr/bin/env bash
# Fleet-canonical i18n generation — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# make-pot / make-mo / make-json / make-php are orchestrated WITHOUT any
# silent `|| true`: set -euo pipefail makes every failure propagate. The
# project identity (text domain, slug) comes from the project-owned seed
# .config/i18n.env, which is PARSED as strict literals — never sourced, so the
# file can never execute shell code.
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 1
}

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    fail "tests/run-i18n.sh must run inside the project DDEV container."
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

ENV_FILE=".config/i18n.env"
[[ -f $ENV_FILE && ! -L $ENV_FILE ]] \
    || fail "Missing or non-regular .config/i18n.env (project-owned seed); set your project identity there."

# Read exactly one literal definition of $1 from the env file. The file is
# never sourced: only plain NAME=value lines (optional export, optional
# single/double quotes) are accepted, and the value must match a strict
# single-line charset. Placeholder values are refused until edited.
read_literal() {
    local name="$1" line value
    local -a matches=()
    while IFS= read -r line; do
        [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?${name}= ]] && matches+=("$line")
    done < "$ENV_FILE"
    [[ ${#matches[@]} -eq 1 ]] \
        || fail "$ENV_FILE must define $name exactly once (found ${#matches[@]})."
    value="${matches[0]#*=}"
    if [[ "$value" == \"*\" && "$value" == *\" ]]; then
        value="${value:1:${#value}-2}"
    elif [[ "$value" == \'*\' && "$value" == *\' ]]; then
        value="${value:1:${#value}-2}"
    fi
    [[ -n "$value" && "$value" != *$'\n'* && "$value" != *$'\r'* ]] \
        || fail "$name must be a non-empty single-line literal."
    [[ "$value" =~ ^[A-Za-z0-9._-]+$ ]] \
        || fail "$name must match [A-Za-z0-9._-]+ (received: $value)."
    [[ "$value" != "your-project-slug" ]] \
        || fail "Edit .config/i18n.env: replace the placeholder identity before generating translations."
    printf '%s' "$value"
}

PROJECT_TEXT_DOMAIN="$(read_literal PROJECT_TEXT_DOMAIN)"
PROJECT_SLUG="$(read_literal PROJECT_SLUG)"

command -v wp > /dev/null 2>&1 || fail "wp (WP-CLI) is required (composer floor: wp-cli/wp-cli-bundle)."

# --slug is explicit: make-pot otherwise defaults it to the source directory's
# basename, which is not necessarily the name the project is distributed under.
wp i18n make-pot . "languages/${PROJECT_TEXT_DOMAIN}.pot" \
    --slug="$PROJECT_SLUG" \
    --exclude=assets/build,node_modules,vendor,.git,tests
wp i18n make-mo languages
wp i18n make-json languages --no-purge
wp i18n make-php languages
