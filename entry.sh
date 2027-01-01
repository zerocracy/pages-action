#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

VERSION="${PAGES_ACTION_VERSION:-0.0.0}"

# Match the true spellings accepted by the GitHub Actions toolkit.
case "${INPUT_ADLESS}" in
    True|TRUE) INPUT_ADLESS=true ;;
esac
case "${INPUT_VERBOSE}" in
    True|TRUE) INPUT_VERBOSE=true ;;
esac

if [ "${INPUT_ADLESS}" != 'true' ] && [ -z "${LATEST_VERSION}" ]; then
    echo "Checking for the latest version of zerocracy/pages-action..."
    if command -v curl >/dev/null 2>&1; then
        declare -a curl_args=(-s --max-time 10)
        token="$(printenv "INPUT_GITHUB-TOKEN" || true)"
        token="${token#"${token%%[![:space:]]*}"}"
        token="${token%"${token##*[![:space:]]}"}"
        if [ -n "${token}" ]; then
            curl_args+=(-H "Authorization: token ${token}")
        fi
        if ! LATEST_VERSION=$(
            curl --fail "${curl_args[@]}" https://api.github.com/repos/zerocracy/pages-action/releases/latest |
                ruby -rjson -e '
                    begin
                      release = JSON.parse(STDIN.read)
                      tag = release["tag_name"] if release.is_a?(Hash)
                      print tag if tag.is_a?(String)
                    rescue JSON::ParserError
                      exit 1
                    end
                '
        ); then
            LATEST_VERSION=""
        fi
        if [ -z "${LATEST_VERSION}" ]; then
            echo "Could not fetch latest version from GitHub API"
            LATEST_VERSION=""
        fi
    else
        echo "curl not available, skipping version check"
        LATEST_VERSION=""
    fi
fi

echo "The 'pages-action' ${VERSION} is running"

github_token=$(printenv "INPUT_GITHUB-TOKEN" || true)
github_token="${github_token#"${github_token%%[![:space:]]*}"}"
github_token="${github_token%"${github_token##*[![:space:]]}"}"
if [ -n "${github_token}" ]; then
    echo "::add-mask::${github_token}"
fi

if [ "${INPUT_VERBOSE}" == 'true' ]; then
    set -x
fi

SELF=$(CDPATH='' cd -- "${1:-$(dirname -- "$0")}" && pwd)

if [ -z "${JUDGES}" ]; then
    BUNDLE_GEMFILE="${SELF}/Gemfile"
    export BUNDLE_GEMFILE
    JUDGES='bundle exec judges'
fi
if [[ "${JUDGES}" == */* && -f "${JUDGES}" ]]; then
    judges_command=("${JUDGES}")
else
    read -r -a judges_command <<< "${JUDGES//$'\n'/ }"
fi
if [[ "${judges_command[0]}" == */* && "${judges_command[0]}" != /* ]]; then
    judges_command[0]="${PWD}/${judges_command[0]}"
fi
echo "The 'judges' gem will be started as: '${JUDGES}'"

# Each run of "judges" goes to the background and the script waits for it,
# because Bash runs no trap until a foreground child exits. So a TERM or an
# INT from a cancelled job reaches "judges" at once, and the script waits for
# it to stop before cleaning up and exiting with the status of that signal.
child=''
run_judges() {
    "${judges_command[@]}" "$@" &
    child=$!
    wait "${child}"
    child=''
}
stop() {
    if [ -n "${child}" ]; then
        kill -TERM "${child}" 2>/dev/null || true
        wait "${child}" || true
    fi
    exit "$1"
}
trap 'stop 143' TERM
trap 'stop 130' INT

run_judges --version

if [ -z "${GITHUB_WORKSPACE}" ]; then
    echo 'Probably you are running this script not from GitHub Actions.'
    echo "Use 'make' instead: it configures all environment variables correctly."
    exit 1
fi
CDPATH='' cd -- "${GITHUB_WORKSPACE}"

case "${INPUT_URL}" in
    *\?*|*\#*)
        echo 'INPUT_URL must not contain a query or fragment' >&2
        exit 1
        ;;
esac
if [ -n "${INPUT_URL}" ] && ! [[ "${INPUT_URL}" =~ ^[hH][tT][tT][pP][sS]?://([^/@[:space:]]+@)?(\[[0-9a-fA-F:.]+\]|[^/:@\[[:space:]][^/:@[:space:]]*)(:[0-9]+)?(/[^\?\#[:space:]]*)?$ ]]; then
    echo 'INPUT_URL must be an absolute URL that starts with http:// or https://' >&2
    exit 1
fi
echo "The workspace directory is: $(pwd)"

# Both discovery and publication need pathname expansion, and either
# discovery pattern may have no matches in a valid workspace.
set +f
shopt -u failglob

if [ -z "${INPUT_FACTBASE}" ]; then
    echo "No factbase parameter provided, looking for *.fb files in current directory..."
    fb_files=()
    candidates=(*.fb)
    if ! shopt -q dotglob; then
        candidates+=(.fb .*.fb)
    fi
    for candidate in "${candidates[@]}"; do
        if [ -f "${candidate}" ]; then
            fb_files+=("${candidate}")
        fi
    done
    if [ ${#fb_files[@]} -eq 0 ]; then
        echo "ERROR: No .fb files found in the current directory."
        echo "Please provide a factbase parameter or ensure there is exactly one .fb file in the directory."
        exit 1
    fi
    if [ ${#fb_files[@]} -gt 1 ]; then
        echo "ERROR: Multiple .fb files found in the current directory:"
        for file in "${fb_files[@]}"; do
            echo "  - ${file}"
        done
        echo "Please specify which factbase to use with the 'factbase' parameter."
        exit 1
    fi
    INPUT_FACTBASE="${fb_files[0]}"
    echo "Auto-detected factbase: ${INPUT_FACTBASE}"
else
    echo "Using provided factbase: ${INPUT_FACTBASE}"
    if [ ! -f "${INPUT_FACTBASE}" ]; then
        echo "ERROR: The factbase '${INPUT_FACTBASE}' is not a file."
        exit 1
    fi
fi

declare -a gopts=()
if [ "${INPUT_VERBOSE}" == 'true' ]; then
    gopts+=("--verbose")
    export GLI_DEBUG=true
else
    echo "Since 'verbose' is not set to 'true', you won't see detailed logs"
fi

if [ -z "${INPUT_OUTPUT}" ]; then
    echo "It is mandatory to specify the 'output' argument, which is the name"
    echo "of a directory where YAML, JSON, and other human-readable files"
    echo "will be generated by the plugin"
    exit 1
fi
# A relative name that starts with a hyphen would be parsed as an option by
# mkdir, mktemp and mv, hence it is anchored to the current directory.
case "${INPUT_OUTPUT}" in
    -*) INPUT_OUTPUT="./${INPUT_OUTPUT}" ;;
esac
mkdir -p -- "${INPUT_OUTPUT}"
echo "The output directory is: ${INPUT_OUTPUT}"

# Render into a temporary directory first. If a judge or a transform fails,
# the previously published files remain untouched. The generated files are
# moved into the requested directory only after the complete render succeeds.
staging=$(mktemp -d -- "${INPUT_OUTPUT}/.pages-action.XXXXXX")
cleanup() {
    rm -rf "${staging}"
}
trap cleanup EXIT

echo "The staging directory is: ${staging}"

name=$(basename "${INPUT_FACTBASE}")
name="${name%.*}"
while [[ "${name}" == .* ]]; do
    name="${name#.}"
done
if [ -z "${name}" ]; then
    name='factbase'
fi
echo "The factbase name is: '${name}'"

# Moving a report onto any symlink in the input path would redirect the next
# run to the export. Compare directory entries, so unrelated links in the
# output directory may still be replaced.
source=${INPUT_FACTBASE}
if [[ "${source}" != /* ]]; then
    source="${PWD%/}/${source}"
fi
while true; do
    if [ ! -f "${source}" ]; then
        echo "Cannot resolve the input factbase: ${source}" >&2
        exit 1
    fi
    source_dir=${source%/*}
    source_dir=${source_dir:-/}
    source_file=${source##*/}
    if [ "${source_dir}" -ef "${INPUT_OUTPUT}" ]; then
        case "${source_file}" in
            "${name}.yaml"|"${name}.xml"|"${name}.json"|"${name}.html"|"${name}-vitals.html"|"${name}-badge.svg")
                echo "Cannot publish over the input factbase: ${source_dir%/}/${source_file}" >&2
                exit 1
                ;;
        esac
    fi
    if [ ! -L "${source}" ]; then
        break
    fi
    # The suffix keeps Bash from dropping trailing newlines in the link target.
    source=$(readlink -n "${source}" && printf .)
    source=${source%.}
    if [[ "${source}" != /* ]]; then
        source="${source_dir%/}/${source}"
    fi
done

# Keep minute-to-second conversion within signed 64-bit range: floor((2^63-1)/60).
max_minutes=153722867280912930

timeout=${INPUT_TIMEOUT}
if [ -z "${timeout}" ]; then
    timeout=3
fi
if ! [[ "${timeout}" =~ ^[1-9][0-9]*$ ]]; then
    echo "INPUT_TIMEOUT must be a positive integer, got: ${timeout}" >&2
    exit 1
fi
if [ "${#timeout}" -gt "${#max_minutes}" ] || [ "${timeout}" -gt "${max_minutes}" ]; then
    echo "INPUT_TIMEOUT must not exceed ${max_minutes} minutes, got: ${timeout}" >&2
    exit 1
fi
timeout=$((timeout * 60))
echo "Each judge will spend up to ${timeout} seconds"

lifetime=${INPUT_LIFETIME}
if [ -z "${lifetime}" ]; then
    lifetime=5
fi
if ! [[ "${lifetime}" =~ ^[1-9][0-9]*$ ]]; then
    echo "INPUT_LIFETIME must be a positive integer, got: ${lifetime}" >&2
    exit 1
fi
if [ "${#lifetime}" -gt "${#max_minutes}" ] || [ "${lifetime}" -gt "${max_minutes}" ]; then
    echo "INPUT_LIFETIME must not exceed ${max_minutes} minutes, got: ${lifetime}" >&2
    exit 1
fi
lifetime=$((lifetime * 60))
echo "The update will run for up to ${lifetime} seconds"
if [ $((lifetime - timeout)) -lt $((timeout / 10)) ]; then
    echo "INPUT_LIFETIME (${lifetime} seconds) must be at least 10 percent bigger than INPUT_TIMEOUT (${timeout} seconds)" >&2
    exit 1
fi

# The "judges" splits these lists on commas and keeps the spaces around each
# name, so "when, what" would mean the columns "when" and " what".
trimmed() {
    awk -F, '{
        for (i = 1; i <= NF; i++) {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", $i)
            if ($i != "" && !seen[$i]++) {
                printf "%s%s", separator, $i
                separator = ","
            }
        }
    }' <<< "${1//$'\n'/ }"
}
INPUT_COLUMNS=$(trimmed "${INPUT_COLUMNS}")
INPUT_HIGHLIGHTED=$(trimmed "${INPUT_HIGHLIGHTED}")
INPUT_HIDDEN=$(trimmed "${INPUT_HIDDEN}")

for f in yaml xml json html; do
    run_judges "${gopts[@]}" print \
        --format "${f}" \
        --columns "${INPUT_COLUMNS}" \
        --highlighted "${INPUT_HIGHLIGHTED}" \
        --hidden "${INPUT_HIDDEN}" \
        --title "${name}" \
        "${INPUT_FACTBASE}" \
        "${staging}/${name}.${f}"
done

declare -a options=()
if [ "${INPUT_VERBOSE}" == 'true' ]; then
    set +x
fi
while IFS= read -r o; do
    v="${o#"${o%%[![:space:]]*}"}"
    v="${v%"${v##*[![:space:]]}"}"
    if [ "${v}" = "" ]; then
        continue
    fi
    if [[ "${v}" == *=* ]]; then
        k="${v%%=*}"
        k="${k%"${k##*[![:space:]]}"}"
        x="${v#*=}"
        x="${x#"${x%%[![:space:]]*}"}"
        v="${k}=${x}"
    fi
    # Judges folds option names to uppercase after collecting duplicate keys.
    # Pass just one cutoff, shared by the judges and both stylesheets.
    if [[ "${v,,}" == "today="* ]]; then
        continue
    fi
    if [[ "${v,,}" == "github_token="* ]]; then
        if [ "${v,,}" = "github_token=" ]; then
            echo "The 'github_token' option is empty, ignoring it"
            continue
        fi
        echo "::add-mask::${v#*=}"
    fi
    options+=("--option=${v}")
done <<< "${INPUT_OPTIONS}"
github_token_found=false
for opt in "${options[@]}"; do
    if [[ "${opt,,}" == "--option=github_token="* ]]; then
        github_token_found=true
        break
    fi
done
if [ "${INPUT_VERBOSE}" == 'true' ]; then
    set -x
fi
if [ "${github_token_found}" == "true" ]; then
    echo "The 'github_token' option is set, using it"
fi
if [ "${github_token_found}" == "false" ]; then
    token="$(printenv "INPUT_GITHUB-TOKEN" || true)"
    token="${token#"${token%%[![:space:]]*}"}"
    token="${token%"${token##*[![:space:]]}"}"
    if [ -z "${token}" ]; then
        echo "The 'github-token' plugin parameter is not set (\$INPUT_GITHUB-TOKEN is empty)"
    else
        echo "The 'github-token' plugin parameter is set, using it"
        set +x
        options+=("--option=github_token=${token}");
        [ "${INPUT_VERBOSE}" == 'true' ] && set -x
        github_token_found=true
    fi
fi

if [ -z "${INPUT_TODAY}" ]; then
    INPUT_TODAY=$(date -u +'%Y-%m-%dT%H:%M:%SZ')
else
    if ! [[ "${INPUT_TODAY}" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})?$ ]]; then
        echo "ERROR: The 'today' input must be an ISO-8601 date-time, like 2026-09-07T12:00:00Z, but it is: '${INPUT_TODAY}'" >&2
        exit 1
    fi
    if ! [[ "${INPUT_TODAY}" =~ (Z|[+-][0-9]{2}:[0-9]{2})$ ]]; then
        INPUT_TODAY="${INPUT_TODAY}Z"
    fi
    # The shape check above counts digits only, while the stylesheets cast this
    # value with xs:dateTime, so an impossible date must be rejected here, not
    # after "judges update" has already spent time and quota on the factbase.
    month=$((10#${INPUT_TODAY:5:2}))
    day=$((10#${INPUT_TODAY:8:2}))
    hour=$((10#${INPUT_TODAY:11:2}))
    minute=$((10#${INPUT_TODAY:14:2}))
    second=$((10#${INPUT_TODAY:17:2}))
    case "${month}" in
        1|3|5|7|8|10|12) last=31 ;;
        4|6|9|11) last=30 ;;
        2)
            year=$((10#${INPUT_TODAY:0:4}))
            if [ $((year % 4)) -eq 0 ] && { [ $((year % 100)) -ne 0 ] || [ $((year % 400)) -eq 0 ]; }; then
                last=29
            else
                last=28
            fi
            ;;
        *) last=0 ;;
    esac
    hour_offset=0
    minute_offset=0
    if [ "${INPUT_TODAY: -1}" != 'Z' ]; then
        offset="${INPUT_TODAY: -5}"
        hour_offset=$((10#${offset:0:2}))
        minute_offset=$((10#${offset:3:2}))
    fi
    if [ "${day}" -lt 1 ] || [ "${day}" -gt "${last}" ] \
        || [ "${hour}" -ge 24 ] || [ "${minute}" -ge 60 ] || [ "${second}" -ge 60 ] \
        || [ "${hour_offset}" -gt 14 ] || [ "${minute_offset}" -ge 60 ] \
        || { [ "${hour_offset}" -eq 14 ] && [ "${minute_offset}" -ne 0 ]; }; then
        echo "ERROR: The 'today' input must be an existing date-time, like 2026-09-07T12:00:00Z, but it is: '${INPUT_TODAY}'" >&2
        exit 1
    fi
    echo "The 'today' is set to: '${INPUT_TODAY}'"
fi
options+=("--option=today=${INPUT_TODAY}")

enriched=${INPUT_FACTBASE}
if [ ! -w "${enriched}" ]; then
    enriched="${staging}/.enriched.fb"
    cat < "${INPUT_FACTBASE}" > "${enriched}"
fi
run_judges "${gopts[@]}" update \
    --shuffle= \
    --no-log \
    --summary=off \
    --lifetime "${lifetime}" \
    --timeout "${timeout}" \
    --max-cycles 1 \
    "${options[@]}" \
    "${SELF}/judges/" "${enriched}"
# @todo #799:30min Hide the properties named in "hidden" from the dumps too.
#  The "hidden" option only reaches the HTML stylesheet of "judges print", so a
#  property named there still stands in the XML, the JSON and the YAML, and the
#  HTML keeps its value in a title attribute. Until "judges" drops such a
#  property from every format, passing the option here only keeps the page and
#  the badge reading the same view of the factbase, it does not hide anything.
run_judges "${gopts[@]}" print \
    --format xml \
    --columns "${INPUT_COLUMNS}" \
    --highlighted "${INPUT_HIGHLIGHTED}" \
    --hidden "${INPUT_HIDDEN}" \
    "${enriched}" \
    "${staging}/${name}.rich.xml"

logo=${INPUT_LOGO}
if [ -z "${logo}" ] && [ "${INPUT_ADLESS}" != 'true' ]; then
    logo=https://www.zerocracy.com/svg/logo.svg
    echo "The default Zerocracy logo will be used: ${logo}"
fi

palette=${INPUT_PALETTE}
if [ -z "${palette}" ]; then
    palette="classic"
    echo "The default Zerocracy palette will be used: ${palette}"
else
    echo "Using provided palette: ${palette}"
fi

if [ "${INPUT_ADLESS}" == 'true' ]; then
    echo 'The output will have no mention of Zerocracy'
else
    echo 'The output HTML will have links to Zerocracy'
fi

url=${INPUT_URL}
while [[ "${url}" == */ ]]; do
    url="${url%/}"
done
if [ -z "${url}" ] && { [ -z "${GITHUB_REPOSITORY_OWNER}" ] || [ -z "${GITHUB_REPOSITORY}" ]; }; then
    echo "The 'url' parameter is empty and GITHUB_REPOSITORY is not known, the page will have no absolute links"
elif [ -z "${url}" ] && [ -n "${GITHUB_SERVER_URL}" ] && [ "${GITHUB_SERVER_URL%/}" != 'https://github.com' ]; then
    echo "Set the 'url' input to the published Pages address on ${GITHUB_SERVER_URL} to enable absolute links."
elif [ -z "${url}" ]; then
    url=https://${GITHUB_REPOSITORY_OWNER}.github.io/${GITHUB_REPOSITORY#*/}
    repo=${GITHUB_REPOSITORY#*/}
    owner=${GITHUB_REPOSITORY_OWNER}
    if [ "${repo,,}" = "${owner,,}.github.io" ]; then
        url=https://${GITHUB_REPOSITORY_OWNER}.github.io
    fi
    echo "The URL of the pages to publish is this one (change it using the 'url' parameter): ${url}"
fi

html=${staging}/${name}-vitals.html

echo "Calculating integrity hashes for CSS files..."
declare -a css_urls=(
    "https://cdn.jsdelivr.net/npm/tacit-css@1.9.7/dist/tacit-css.min.css"
    "https://cdn.jsdelivr.net/npm/drops@0.3.2/dist/drops-0.3.2.min.css"
)
declare -a css_hashes=(
    "D/LLHCkqHnoJ7y04sSEBX95s7wMjBn45wtHneRfp03QBgt6+a6Pz2eLUC4N1CAI0"
    "p1uPBv+9Vp2mQmUJHUrsDnDVbg88Upi66Gf8uTcVy0I2ZIHbSUIEj3q+S6D7B1Lz"
)
if [ "${INPUT_ADLESS}" != 'true' ]; then
    css_urls+=("https://www.zerocracy.com/css/palette.css")
    css_hashes+=("qHLQECQpsl5ded8ztb55ayHqxsGIT9cLHxPH1jOszgf/0HsckECmdIgvAp/PgwZ0")
fi
css_links=""
for i in "${!css_urls[@]}"; do
    css="${css_urls[$i]}"
    hash="${css_hashes[$i]}"
    echo "Using pinned hash for: ${css}"
    css_links="${css_links}${css}|${hash}"$'\n'
done
css_links="${css_links%$'\n'}"

echo "Calculating integrity hashes for JS files..."
# Tablesorter 2.32.0 uses $.trim and $.isFunction, removed in jQuery 4.
# UNPKG serves Chroma's .cjs bundle with a browser-compatible JavaScript MIME type.
declare -a js_urls=(
    "https://cdnjs.cloudflare.com/ajax/libs/jquery/3.8.0/jquery.min.js"
    "https://cdnjs.cloudflare.com/ajax/libs/jquery.tablesorter/2.32.0/js/jquery.tablesorter.min.js"
    "https://cdn.jsdelivr.net/npm/chart.js@4.6.3"
    "https://unpkg.com/chroma-js@3.3.0/dist/chroma.min.cjs"
)
declare -a js_hashes=(
    "y+mmtWM/UTOfSHNDviSCB4KK3sjOB+d26CdhTfXdfo+iil53SyrMmplvPuHHGfaD"
    "ArwQRauoLx1SFi62tbVaz0/5G73uk4P9LSFlRxe0JBRcw1DuzgAFIt0EG8XNtHXp"
    "15+MaZPOQzB6LgzespevqKOM2SRE6r5627BhWsFOtm0OQQS0adbw35Gsmt3mxPVE"
    "nk/jR5bDKx9yxoGjXnZnxJXXfH4DIVbww1bwAPSk31/1Ec/PX0PIKVszDvWMP8A5"
)
js_links=""
for i in "${!js_urls[@]}"; do
    js="${js_urls[$i]}"
    hash="${js_hashes[$i]}"
    echo "Using pinned hash for: ${js}"
    js_links="${js_links}${js}|${hash}"$'\n'
done
js_links="${js_links%$'\n'}"

css=$(cat "${SELF}/target/css/main.css")
js=$(cat "${SELF}/${INPUT_JS_FILE:-target/js/main.js}")
fbe=$(cd "${SELF}" && bundle info fbe | sed -nE '1s/^[[:space:]]*\*[[:space:]]+fbe[[:space:]]+\(([^)]+)\).*/\1/p') || fbe=''
java -cp "${SELF}/target/*" net.sf.saxon.Transform \
    "-s:${staging}/${name}.rich.xml" \
    "-xsl:${SELF}/target/xsl/vitals.xsl" \
    "-o:${html}" \
    "today=${INPUT_TODAY}" \
    "version=${VERSION}" \
    "latest-version=${LATEST_VERSION}" \
    "factbase-bytes=$(wc -c < "${INPUT_FACTBASE}")" \
    "fbe=${fbe:-unavailable}" \
    "name=${name}" \
    "logo=${logo}" \
    "palette=${palette}" \
    "url=${url}" \
    "adless=${INPUT_ADLESS}" \
    "css-links=${css_links}" \
    "js-links=${js_links}" \
    "css=${css}" \
    "js=${js}"
html-minifier "${html}" --config-file "${SELF}/html-minifier-config.json" -o "${html}"
echo "HTML generated at: ${html}"

svg=${staging}/${name}-badge.svg
java -cp "${SELF}/target/*" net.sf.saxon.Transform \
    "-s:${staging}/${name}.rich.xml" \
    "-xsl:${SELF}/target/xsl/badge.xsl" \
    "-o:${svg}" \
    "today=${INPUT_TODAY}" \
    "adless=${INPUT_ADLESS}"
echo "SVG badge generated at: ${svg}"

rm "${staging}/${name}.rich.xml"

summary="${staging}/.summary"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    BUNDLE_GEMFILE="${SELF}/Gemfile" bundle exec ruby "${SELF}/makes/write-summary.rb" "${html}" "${summary}"
fi

echo "Publishing generated files to: ${INPUT_OUTPUT}"
ruby "${SELF}/makes/publish.rb" "${staging}" "${INPUT_OUTPUT}" "${name}"

if [ -f "${summary}" ]; then
    cat "${summary}" >> "${GITHUB_STEP_SUMMARY}"
fi
