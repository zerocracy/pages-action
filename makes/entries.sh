#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

base=$(realpath "$(dirname "$0")/..")

# Each fixture supplies its own action inputs, including deliberate omissions.
unset "${!INPUT_@}"

mkdir -p "${base}/target/entries-logs"
# Keep a second runner from clearing the active entry's workspace and log.
exec 9<"${base}/target/entries-logs"
ruby -e 'abort("Entry tests are already running in this checkout") unless File.for_fd(9).flock(File::LOCK_EX | File::LOCK_NB)'

run_entry() {
    local script="$1" sh logfile
    sh=${script#"${base}/entries/"}
    rm -rf "${base}/target/${sh}"
    mkdir -p "${base}/target/${sh}" "$(dirname "${base}/target/entries-logs/${sh}.txt")"
    logfile="${base}/target/entries-logs/${sh}.txt"
    if (cd "${base}/target/${sh}" && exec env -u INPUT_GITHUB-TOKEN "${script}" "${base}") 9<&- </dev/null > "${logfile}" 2>&1; then
        echo "👍🏻 ${sh} passed"
    else
        if [ ! -s "${logfile}" ]; then
            echo "❌ ${sh} failed, the log is empty"
        else
            echo "❌ ${sh} failed, here is the log:"
            cat "${logfile}"
        fi
        exit 1
    fi
}

find "${base}/entries" -type f -name '*.sh' -print0 | {
    found=false
    while IFS= read -r -d '' script; do
        found=true
        run_entry "${script}"
    done
    if [ "${found}" = false ]; then
        echo "No entry scripts found in ${base}/entries" >&2
        exit 1
    fi
}
