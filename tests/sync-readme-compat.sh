#!/usr/bin/env bash
# README compatibility region + badge row sync — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# Writes the two generated README blocks from the project header:
#   - the `compat` region (T6b named markers) with WordPress/PHP/Version facts
#   - the `badges` region (T6b named markers) with shields.io badges for
#     WordPress/PHP/Version and the optional License header field
# The header is the single source of truth (style.css for a theme, the unique
# root plugin PHP file for a plugin). A missing header field omits its line /
# badge; it never invents a default. Markers must already exist exactly once
# per region, paired and non-overlapping; otherwise the writer refuses without
# touching README.md. Everything outside the marked regions is preserved
# byte-identically, and repeated runs are byte-idempotent.
#
# This is a manual project tool (report/tool class), not wired into update or
# the blocking gate. Run it after bumping the project header, then run
# `bash tests/check-readme.sh`.
#
# Usage: bash tests/sync-readme-compat.sh [--check]
# Exit:  0 updated or already current, 1 --check found drift, 2 refusal.
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 2
}

CHECK=0
if [[ $# -gt 0 ]]; then
    [[ $# -eq 1 && "$1" == "--check" ]] || fail "usage: bash tests/sync-readme-compat.sh [--check]"
    CHECK=1
fi

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    fail "tests/sync-readme-compat.sh must run inside the project DDEV container."
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

[[ ! -L README.md ]] || fail "README.md must be a regular file (symbolic links are refused)"
[[ -f README.md ]] || fail "README.md is missing"

# --- Main file detection (same rules as check-readme.sh) ---------------------
PIPELINE=""
MAIN_FILE=""
if [[ -f style.css ]] && grep -qiE '^[[:space:]/#*@]*Theme Name[[:space:]]*:' style.css; then
    PIPELINE="theme"
    MAIN_FILE="style.css"
else
    candidates=()
    for f in ./*.php; do
        [[ -f "$f" ]] || continue
        if grep -qiE '^[[:space:]/#*@]*Plugin Name[[:space:]]*:' "$f"; then
            candidates+=("${f#./}")
        fi
    done
    case ${#candidates[@]} in
        0) fail "no plugin header found (no root *.php carries 'Plugin Name:') — cannot read the project header" ;;
        1) PIPELINE="plugin"; MAIN_FILE="${candidates[0]}" ;;
        *) fail "ambiguous plugin header: ${candidates[*]} — exactly one root PHP file must carry 'Plugin Name:'" ;;
    esac
fi
[[ -n "${PIPELINE}" ]] || fail "could not determine the pipeline (no style.css theme header, no plugin header)"

header_field() {
    sed -nE "s|^[[:space:]/#*@]*$1[[:space:]]*:[[:space:]]*(.*)|\1|Ip; t q; b; :q; q" "$MAIN_FILE"
}

trim() {
    printf '%s' "$1" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
}

version="$(trim "$(header_field 'Version')")"
requires="$(trim "$(header_field 'Requires at least')")"
tested="$(trim "$(header_field 'Tested up to')")"
php="$(trim "$(header_field 'Requires PHP')")"
license="$(trim "$(header_field 'License')")"

TMP_DIR=""
TMP_README=""
cleanup() {
    if [[ -n "$TMP_README" ]]; then
        rm -f -- "$TMP_README"
    fi
    if [[ -n "$TMP_DIR" ]]; then
        rm -rf -- "$TMP_DIR"
    fi
}
trap cleanup EXIT

TMP_DIR="$(mktemp -d /tmp/wp-harness-readme.XXXXXX)"
COMPAT_CONTENT="$TMP_DIR/compat"
BADGES_CONTENT="$TMP_DIR/badges"

# --- Generate the two blocks from the header (absence = omitted line) --------
{
    if [[ -n "$requires" && -n "$tested" ]]; then
        printf -- '- WordPress **%s+** (tested up to **%s**)\n' "$requires" "$tested"
    elif [[ -n "$requires" ]]; then
        printf -- '- WordPress **%s+**\n' "$requires"
    elif [[ -n "$tested" ]]; then
        printf -- '- WordPress (tested up to **%s**)\n' "$tested"
    fi
    if [[ -n "$php" ]]; then
        printf -- '- PHP **%s+**\n' "$php"
    fi
    if [[ -n "$version" ]]; then
        printf -- '- Version **%s**\n' "$version"
    fi
} > "$COMPAT_CONTENT"

encode_badge_value() {
    local value="$1"
    value="${value// /%20}"
    value="${value//+/%2B}"
    printf '%s' "$value"
}

encode_license_badge_value() {
    local value="$1"
    value="${value//-/--}"
    value="${value// /%20}"
    value="${value//+/%2B}"
    printf '%s' "$value"
}

{
    if [[ -n "$tested" ]]; then
        encoded="$(encode_badge_value "$tested")"
        printf '[![WordPress tested](https://img.shields.io/badge/WordPress%%20tested-%s-21759b)](https://wordpress.org/)\n' "$encoded"
    fi
    if [[ -n "$requires" ]]; then
        encoded="$(encode_badge_value "${requires}+")"
        printf '[![WordPress requires](https://img.shields.io/badge/WordPress%%20requires-%s-21759b)](https://wordpress.org/)\n' "$encoded"
    fi
    if [[ -n "$php" ]]; then
        encoded="$(encode_badge_value "${php}+")"
        printf '[![PHP](https://img.shields.io/badge/PHP-%s-8892BF)](https://www.php.net/)\n' "$encoded"
    fi
    if [[ -n "$version" ]]; then
        encoded="$(encode_badge_value "$version")"
        printf '[![Version](https://img.shields.io/badge/version-%s-2E77BC)](https://wordpress.org/)\n' "$encoded"
    fi
    if [[ -n "$license" ]]; then
        encoded="$(encode_license_badge_value "$license")"
        printf '[![License](https://img.shields.io/badge/license-%s-brightgreen)](https://www.gnu.org/licenses/gpl-2.0.html)\n' "$encoded"
    fi
} > "$BADGES_CONTENT"

# --- Fail closed on absent, duplicated, nested or overlapping markers ---------
validate_markers() {
    awk '
        function report(message) {
            messages = messages message "\n"
            bad = 1
        }
        /^[[:blank:]]*<!-- harness:region:compat:start -->[[:blank:]]*$/ {
            if (open != "") report("nested or overlapping region marker: compat start while " open " is open")
            if (compat_start) report("duplicate compat start marker")
            compat_start = 1
            if (open == "") open = "compat"
            next
        }
        /^[[:blank:]]*<!-- harness:region:compat:end -->[[:blank:]]*$/ {
            if (open == "") report("unmatched compat end marker")
            else if (open != "compat") report("overlapping region marker: compat end while " open " is open")
            if (compat_end) report("duplicate compat end marker")
            compat_end = 1
            if (open == "compat") open = ""
            next
        }
        /^[[:blank:]]*<!-- harness:region:badges:start -->[[:blank:]]*$/ {
            if (open != "") report("nested or overlapping region marker: badges start while " open " is open")
            if (badges_start) report("duplicate badges start marker")
            badges_start = 1
            if (open == "") open = "badges"
            next
        }
        /^[[:blank:]]*<!-- harness:region:badges:end -->[[:blank:]]*$/ {
            if (open == "") report("unmatched badges end marker")
            else if (open != "badges") report("overlapping region marker: badges end while " open " is open")
            if (badges_end) report("duplicate badges end marker")
            badges_end = 1
            if (open == "badges") open = ""
            next
        }
        END {
            if (open != "") report("unterminated region marker: " open " is still open")
            if (!compat_start || !compat_end) report("README.md must contain one paired compat region (<!-- harness:region:compat:start/end -->)")
            if (!badges_start || !badges_end) report("README.md must contain one paired badges region (<!-- harness:region:badges:start/end -->)")
            if (messages != "") print messages
            exit (bad ? 2 : 0)
        }
    ' README.md
}

if ! marker_errors="$(validate_markers)"; then
    if [[ -n "$marker_errors" ]]; then
        printf '%s\n' "$marker_errors" >&2
    fi
    fail "README.md region markers are missing, duplicated, nested or overlapping — refusing to write"
fi

# --- Replace only the bytes between paired markers ----------------------------
TMP_README="$(mktemp "$ROOT/README.md.wp-harness.XXXXXX")"
ends_newline=0
last_byte="$(tail -c 1 README.md | od -An -t u1 | tr -d '[:space:]')"
if [[ "$last_byte" == "10" ]]; then
    ends_newline=1
fi

awk -v compat_file="$COMPAT_CONTENT" -v badges_file="$BADGES_CONTENT" '
    function emit(path,   line) {
        while ((getline line < path) > 0) {
            print line
        }
        close(path)
    }
    {
        if ($0 ~ /^[[:blank:]]*<!-- harness:region:compat:start -->[[:blank:]]*$/) {
            print
            inside = "compat"
            next
        }
        if (inside == "compat" && $0 ~ /^[[:blank:]]*<!-- harness:region:compat:end -->[[:blank:]]*$/) {
            emit(compat_file)
            inside = ""
            print
            next
        }
        if (inside == "compat") {
            next
        }
        if ($0 ~ /^[[:blank:]]*<!-- harness:region:badges:start -->[[:blank:]]*$/) {
            print
            inside = "badges"
            next
        }
        if (inside == "badges" && $0 ~ /^[[:blank:]]*<!-- harness:region:badges:end -->[[:blank:]]*$/) {
            emit(badges_file)
            inside = ""
            print
            next
        }
        if (inside == "badges") {
            next
        }
        print
    }
' README.md > "$TMP_README"

if [[ "$ends_newline" -eq 0 ]]; then
    truncate -s -1 "$TMP_README"
fi

if cmp -s "$TMP_README" README.md; then
    if [[ "$CHECK" -eq 1 ]]; then
        echo "sync-readme-compat: README.md is up to date (pipeline=$PIPELINE main=$MAIN_FILE)"
    else
        echo "sync-readme-compat: no changes (pipeline=$PIPELINE main=$MAIN_FILE)"
    fi
    exit 0
fi

if [[ "$CHECK" -eq 1 ]]; then
    echo "sync-readme-compat: README.md differs from the project header (pipeline=$PIPELINE main=$MAIN_FILE)" >&2
    exit 1
fi

chmod --reference=README.md "$TMP_README"
mv -f -- "$TMP_README" README.md
TMP_README=""
echo "sync-readme-compat: updated README.md (pipeline=$PIPELINE main=$MAIN_FILE)"
