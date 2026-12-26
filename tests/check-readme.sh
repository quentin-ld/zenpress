#!/usr/bin/env bash
# README conformance check — MANAGED by wp-harness-factory.
# Edits in this file are overwritten by the next harness update.
#
# Ported from the legacy harness `_readme_check` (wave W5.3b; W5b T8b.1 extends
# it). Design decision (documented in docs/workflows.md and the factory plan):
# the port carries the structure-independent and announced-fact checks —
#   ST7  readme.txt missing (plugins; themes get an explicit skip note)
#   DR7  readme.txt "Stable tag" vs the header "Version" (absence is a finding)
#   DR8  "Requires at least" / "Tested up to" / "Requires PHP": readme.txt vs header
#   LK2  README.md link with an empty target
#   DR1-DR4 compatibility region fields vs the project header (W5b T8b.1)
#   DR5-DR6 README badges vs the project header (W5b T8b.1)
#   ST3  README.md has no compatibility region (absence is a finding)
#   ST5  README table shape (lone row / missing separator) (W5b T8b.3)
#   LK1  README image references a missing project file (W5b T8b.3)
#   PR2  features/docs bullets need a bold lead-in (W5b T8b.3)
#   ST1  README.md starts with an H1 title (W5b T8b.3)
#   ST2  banner image followed directly by the badge row (W5b T8b.3)
#   ST6  required badges (+ public tested/downloads) (W5b T8b.3)
#   LIC1 LICENSE file, header License and readme.txt License GPLv2 (W5b T8b.3)
# The compatibility region uses the T6b named regional marker syntax:
#   <!-- harness:region:compat:start --> / <!-- harness:region:compat:end -->
# The legacy marker spelling `harness:compat:start|end` (without `region:`) is
# intentionally NOT recognized — one syntax only, mapping documented in
# docs/updates.md. The README blocks are generated from the header by the
# sibling `sync-readme-compat.sh` (W5b T8b.2).
#
# Port notes (intent over legacy defects; documented in docs/updates.md):
# ST1/ST2 are emitted as real findings (legacy `_readme_opening` printed TSV
# records to stdout without feeding the findings counter) and keep the legacy
# line locator for line-anchored findings (README.md:<line>); the markdown
# `<path>` image form strips the closing `>` too (legacy left it attached).
#
# Classification: REPORT (ADR 0007) — deterministic but advisory; the factory
# does not wire it as a blocking gate step. The exit code is a machine signal
# (0 clean, 1 findings, 2 refusal) so a project may wire it itself.
#
# Usage: bash tests/check-readme.sh
# Exit:  0 clean, 1 findings, 2 refusal (missing main file / ambiguous header).
set -euo pipefail

fail() {
    echo "Error: $*" >&2
    exit 2
}

findings=0
finding() {
    printf '  [%s] %s\n' "$1" "$2" >&2
    findings=$((findings + 1))
}

if [[ "${IS_DDEV_PROJECT:-}" != "true" ]]; then
    fail "tests/check-readme.sh must run inside the project DDEV container."
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"

if [[ ! -f README.md ]]; then
    fail "README.md is missing"
fi

# --- Main file detection -----------------------------------------------------
# Plugin: the root-level PHP file carrying the "Plugin Name:" header (exactly
# one expected). Theme: style.css carrying "Theme Name:".
PIPELINE="${WP_HARNESS_PIPELINE:-}"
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
        0) fail "no plugin header found (no root *.php carries 'Plugin Name:') — cannot check announced facts" ;;
        1) PIPELINE="plugin"; MAIN_FILE="${candidates[0]}" ;;
        *) fail "ambiguous plugin header: ${candidates[*]} — exactly one root PHP file must carry 'Plugin Name:'" ;;
    esac
fi
[[ -n "${PIPELINE}" ]] || fail "could not determine the pipeline (no style.css theme header, no plugin header)"

# --- Field extraction (legacy _readme_header / _readme_txt semantics) ---------
header_field() {
    # One field of the project header (style.css for a theme, the plugin file
    # for a plugin). Case-insensitive, first match, comment prefixes allowed.
    # The sed quit construct (t q / :q / q) stops after the first match without
    # a pipe — no SIGPIPE guard needed, no `|| true` failure swallow.
    [[ -f "$MAIN_FILE" ]] || return 0
    sed -nE "s|^[[:space:]/#*@]*$1[[:space:]]*:[[:space:]]*(.*)|\1|Ip; t q; b; :q; q" "$MAIN_FILE"
}

txt_field() {
    # One field of readme.txt, the file WordPress.org parses.
    [[ -f readme.txt ]] || return 0
    sed -nE "s|^$1:[[:space:]]*(.*)|\1|Ip; t q; b; :q; q" readme.txt
}

norm() {
    # Legacy _readme_norm: URL-encoding and whitespace normalization.
    printf '%s' "$1" | sed -e 's/%2[bB]/+/g' -e 's/%20//g' | tr -d '[:space:]' \
        | sed 's/+$//'
}

expect() {
    # $1 check id, $2 what, $3 announced, $4 declared, $5 where announced.
    # Skip when either side is absent (the file does not declare it).
    local announced="$3" declared="$4"
    [[ -n "$announced" && -n "$declared" ]] || return 0
    [[ "$(norm "$announced")" == "$(norm "$declared")" ]] && return 0
    finding "$1" "$5 announces $2 '$announced'; the header declares '$declared'"
}

# --- Compatibility region and badges (legacy DR1-DR6 / ST3) -------------------
compat_region_present() {
    # T6b named region markers, opening before closing; legacy markers are not
    # recognized. Surrounding blanks are tolerated like the T6b marker parser.
    awk '
        /^[[:blank:]]*<!-- harness:region:compat:start -->[[:blank:]]*$/ { started = 1; next }
        started && /^[[:blank:]]*<!-- harness:region:compat:end -->[[:blank:]]*$/ { closed = 1; exit }
        END { exit ((started && closed) ? 0 : 1) }
    ' README.md
}

compat_region_lines() {
    awk '
        /^[[:blank:]]*<!-- harness:region:compat:start -->[[:blank:]]*$/ {
            if (!inside) { inside = 1; next }
        }
        inside && /^[[:blank:]]*<!-- harness:region:compat:end -->[[:blank:]]*$/ { exit }
        inside { print }
    ' README.md
}

compat_region_field() {
    # $1 extended regex whose group 1 is the value (legacy _readme_region_field:
    # markup `*` and backticks stripped before parsing, first matching line).
    compat_region_lines | sed -E 's/[*`]//g' | sed -nE "s|$1|\1|p" | sed -n '1p'
}

readme_badge() {
    # $1 badge slug as shields.io spells it. Digits and dots only after the
    # dash; first occurrence in file order (legacy _readme_badge semantics).
    awk -v slug="$1" '
        BEGIN {
            prefix = "badge/" slug "-"
            pattern = prefix "[0-9][0-9.]*"
        }
        {
            if (match($0, pattern)) {
                print substr($0, RSTART + length(prefix), RLENGTH - length(prefix))
                exit
            }
        }
    ' README.md
}

# --- Shape / opening / badges / license (legacy ST1, ST2, ST5, ST6, LK1, PR2, LIC1)
readme_tables() {
    # Run of pipe-leading lines = one table; line 2 must be the separator row.
    awk '
        function flush() {
            if (!open) return
            if (rows < 2) { print start "\tlone" }
            else if (sep !~ /^[[:space:]]*\|[[:space:]:|-]*\|?[[:space:]]*$/ || sep !~ /-/) {
                print start "\tnosep"
            }
            open = 0; rows = 0; sep = ""
        }
        /^[[:space:]]*(```|~~~)/ { flush(); fence = !fence; next }
        fence { next }
        /^[[:space:]]*\|/ {
            if (!open) { open = 1; start = NR }
            rows++
            if (rows == 2) sep = $0
            next
        }
        { flush() }
        END { flush() }
    ' README.md
}

readme_images() {
    # Emit line<TAB>path for markdown images and <img src="..."> tags.
    awk '
        BEGIN { q = "\"" sprintf("%c", 39) }
        {
            rest = $0
            while (match(rest, /!\[[^]]*\]\([^)[:space:]]+/)) {
                path = substr(rest, RSTART, RLENGTH)
                sub(/^!\[[^]]*\]\(/, "", path)
                if (substr(path, 1, 1) == "<") {
                    path = substr(path, 2)
                    sub(/>$/, "", path)
                }
                print NR "\t" path
                rest = substr(rest, RSTART + RLENGTH)
            }
            rest = $0
            while (match(rest, "<[Ii][Mm][Gg][^>]*[Ss][Rr][Cc][[:space:]]*=[[:space:]]*[" q "]")) {
                rest = substr(rest, RSTART + RLENGTH)
                path = rest
                sub("[" q "].*", "", path)
                print NR "\t" path
            }
        }
    ' README.md
}

readme_bullets() {
    # Bullets inside the exact features/docs headings need a bold lead-in.
    awk '
        BEGIN {
            head["## Features"] = 1
            head["## What it does"] = 1
            head["## Documentation"] = 1
            head["## Docs"] = 1
            head["## Documentation index"] = 1
        }
        /^[[:space:]]*(```|~~~)/ { fence = !fence; next }
        fence { next }
        /^#{1,2} / {
            line = $0
            sub(/[[:space:]]+$/, "", line)
            inside = (line in head)
            next
        }
        !inside { next }
        /^[[:space:]]*[-*+] / {
            rest = $0
            sub(/^[[:space:]]*[-*+] +/, "", rest)
            if (substr(rest, 1, 2) != "**") print NR "\t" $0
        }
    ' README.md
}

readme_opening() {
    # ST1 first non-blank line is an H1; ST2 banner image then badge row.
    # Emits legacy TSV check_id<TAB>line<TAB>message; 0 = global absence.
    awk '
        function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
        {
            raw = $0
            line = trim(raw)
            if (!first && line != "") {
                first = NR
                if (line !~ /^#[[:space:]]+[^[:space:]]/)
                    print "ST1\t" NR "\tREADME.md does not start with an H1 title"
            }
            if (image == 0 && raw !~ /img\.shields\.io/ && (raw ~ /!\[[^]]*\]\(/ || raw ~ /<[Ii][Mm][Gg][^>]*[Ss][Rr][Cc][[:space:]]*=/)) {
                image = NR
                if (badge > 0) print "ST2\t" image "\tREADME.md puts the badge row before its banner"
                between = 0
                next
            }
            if (badge == 0 && raw ~ /img\.shields\.io/) {
                badge = NR
                if (image == 0) print "ST2\t" NR "\tREADME.md puts the badge row before its banner"
                else if (between) print "ST2\t" image "\tREADME.md banner is not followed directly by the badge row"
                next
            }
            if (image > 0 && badge == 0 && line != "" && line !~ /^<!--/) between = 1
        }
        END {
            if (image == 0) print "ST2\t0\tREADME.md has no banner image"
            else if (badge == 0) print "ST2\t0\tREADME.md has no badge row after its banner"
        }
    ' README.md
}

check_shape() {
    local line kind path
    while IFS=$'\t' read -r line kind; do
        [[ -n "$line" ]] || continue
        if [[ "$kind" == "lone" ]]; then
            finding ST5 "README.md:${line} is a table row with no header and separator row above it"
        else
            finding ST5 "README.md:${line} opens a table whose second row is not a separator row"
        fi
    done < <(readme_tables)

    while IFS=$'\t' read -r line path; do
        [[ -n "$path" ]] || continue
        path="${path%%#*}"
        path="${path%%\?*}"
        [[ -n "$path" ]] || continue
        if [[ "$path" == /* || "$path" == "//"* || "$path" == "#"* ]]; then
            continue
        fi
        if [[ "$path" =~ ^[[:alpha:]][[:alnum:]+.-]*: ]]; then
            continue
        fi
        if [[ -e "$ROOT/$path" ]]; then
            continue
        fi
        finding LK1 "README.md:${line} references '${path}', which is not in the project"
    done < <(readme_images)

    while IFS=$'\t' read -r line _text; do
        [[ -n "$line" ]] || continue
        finding PR2 "README.md:${line} opens a features or docs bullet without a bold lead-in"
    done < <(readme_bullets)
}

check_opening() {
    local check_id line message detail
    while IFS=$'\t' read -r check_id line message; do
        [[ -n "$check_id" ]] || continue
        if [[ "$line" =~ ^[1-9][0-9]*$ ]]; then
            detail="${message#README.md }"
            finding "$check_id" "README.md:${line} ${detail}"
        else
            finding "$check_id" "$message"
        fi
    done < <(readme_opening)
}

check_badges() {
    local public=0 declared=""
    if [[ -f .harness/public ]]; then
        declared="$(tr -d '[:space:]' < .harness/public | tr '[:upper:]' '[:lower:]')"
        case "$declared" in
            ""|0|false|no|off) public=0 ;;
            *) public=1 ;;
        esac
    fi

    if ! grep -qE 'badge/WordPress%20requires-[0-9][0-9.]*' README.md; then
        finding ST6 'README.md has no WordPress requires badge'
    fi
    if ! grep -qE 'badge/PHP-[0-9][0-9.]*' README.md; then
        finding ST6 'README.md has no PHP badge'
    fi
    if ! grep -qE 'badge/version-[^-)]' README.md; then
        finding ST6 'README.md has no version badge'
    fi
    if ! grep -qE 'badge/license-[^)]' README.md; then
        finding ST6 'README.md has no license badge'
    fi
    if [[ "$public" -eq 1 ]]; then
        if ! grep -qE 'badge/WordPress%20tested-[0-9][0-9.]*' README.md; then
            finding ST6 'README.md has no WordPress tested badge'
        fi
        if ! grep -qE 'img\.shields\.io/wordpress/plugin/dt/' README.md; then
            finding ST6 'README.md has no WordPress downloads badge'
        fi
    fi
}

check_license() {
    local license_value=""
    if [[ ! -f LICENSE ]]; then
        finding LIC1 'LICENSE is missing'
    elif ! grep -qi 'GNU GENERAL PUBLIC LICENSE' LICENSE \
        || ! grep -qE 'Version[[:space:]]+2' LICENSE; then
        finding LIC1 'LICENSE does not carry the GNU GPL version 2 text'
    fi

    license_value="$(header_field 'License')"
    if [[ -z "$license_value" ]]; then
        finding LIC1 'the plugin/theme header declares no License'
    elif ! grep -qiE 'gpl|general public license' <<<"$license_value"; then
        finding LIC1 "the header declares '${license_value}', which is not GPLv2"
    elif grep -qiE 'gpl[- ]?v?3|version[[:space:]]*3|v3\b' <<<"$license_value"; then
        finding LIC1 "the header declares '${license_value}', which is not GPLv2"
    elif ! grep -qiE 'gpl[- ]?v?2|version[[:space:]]*2|v2\b|gpl-2' <<<"$license_value"; then
        finding LIC1 "the header declares '${license_value}', which is not GPLv2"
    fi

    license_value="$(txt_field 'License')"
    if [[ -n "$license_value" ]] && ! grep -qiE 'gpl[- ]?v?2|version[[:space:]]*2|v2\b|gpl-2' <<<"$license_value"; then
        finding LIC1 "readme.txt declares '${license_value}', which is not GPLv2"
    fi
}

# --- The checks ---------------------------------------------------------------
version="$(header_field 'Version')"
requires="$(header_field 'Requires at least')"
tested="$(header_field 'Tested up to')"
php="$(header_field 'Requires PHP')"

if compat_region_present; then
    expect DR1 'WordPress requires' \
        "$(compat_region_field '^- WordPress ([0-9][0-9.]*)[+]?.*')" \
        "$requires" 'the compatibility region'
    expect DR2 'WordPress tested up to' \
        "$(compat_region_field '.*[(]tested up to ([0-9][0-9.]*)[)].*')" \
        "$tested" 'the compatibility region'
    expect DR3 'PHP requires' \
        "$(compat_region_field '^- PHP ([0-9][0-9.]*)[+]?.*')" \
        "$php" 'the compatibility region'
    expect DR4 'version' \
        "$(compat_region_field '^- Version (.+)')" \
        "$version" 'the compatibility region'
else
    finding ST3 "README.md has no 'compat' region; the announced requirements are hand-written or absent"
fi
expect DR5 'version' "$(readme_badge 'version')" "$version" 'a badge'
expect DR6 'WordPress requires' \
    "$(readme_badge 'WordPress%20requires')" "$requires" 'a badge'
expect DR6 'WordPress tested up to' \
    "$(readme_badge 'WordPress%20tested')" "$tested" 'a badge'
expect DR6 'PHP requires' "$(readme_badge 'PHP')" "$php" 'a badge'

if [[ "$PIPELINE" == "plugin" && ! -f readme.txt ]]; then
    finding ST7 "readme.txt is missing (WordPress.org parses it; the stable tag is part of its header block)"
elif [[ -f readme.txt ]]; then
    stable="$(txt_field 'Stable tag')"
    if [[ -z "$stable" ]]; then
        declared=""
        [[ -n "$version" ]] && declared="; the header declares '$version'"
        finding DR7 "readme.txt declares no 'Stable tag'${declared}"
    fi
    expect DR7 "the stable tag" "$stable" "$version" 'readme.txt'
    expect DR8 "WordPress requires" "$(txt_field 'Requires at least')" "$requires" 'readme.txt'
    expect DR8 "WordPress tested up to" "$(txt_field 'Tested up to')" "$tested" 'readme.txt'
    expect DR8 "PHP requires" "$(txt_field 'Requires PHP')" "$php" 'readme.txt'
else
    echo "note: readme.txt absent — header/readme.txt coherence skipped for this $PIPELINE (report class)"
fi

# LK2: a link to nowhere — `](` closed with nothing between.
# awk exits 0 on no match, so an empty result needs no `|| true` guard.
empty_links="$(awk '/\]\([[:space:]]*\)/ { print NR }' README.md | paste -sd, -)"
if [[ -n "$empty_links" ]]; then
    finding LK2 "README.md has a link with an empty target at line(s) ${empty_links}"
fi

check_shape
check_opening
check_badges
check_license

# --- Verdict -------------------------------------------------------------------
if [[ $findings -eq 0 ]]; then
    echo "readme check: no findings (pipeline=$PIPELINE main=$MAIN_FILE)"
    exit 0
fi
echo "readme check: $findings finding(s) — an announced fact disagrees with the header (report class: advisory, not wired as a blocking gate)" >&2
exit 1
