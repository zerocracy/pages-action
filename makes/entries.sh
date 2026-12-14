#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

base=$(realpath "$(dirname "$0")/..")

mkdir -p "${base}/target/entries-logs"
find "${base}/entries" -type f -name '*.sh' -print0 | while IFS= read -r -d '' script; do
    sh=${script#"${base}/entries/"}
    rm -rf "${base}/target/${sh}"
    mkdir -p "${base}/target/${sh}" "$(dirname "${base}/target/entries-logs/${sh}.txt")"
    logfile="${base}/target/entries-logs/${sh}.txt"
    if (cd "${base}/target/${sh}" && exec "${script}" "${base}") </dev/null > "${logfile}" 2>&1; then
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
done
