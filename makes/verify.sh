#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

tree target/fb/

for suffix in -vitals.html -badge.svg .html .xml .json .yaml; do
    file="target/fb/pages/simple${suffix}"
    if [ ! -f "${file}" ] || [ ! -s "${file}" ]; then
        echo "Missing or empty: ${file}" >&2
        exit 1
    fi
done

ruby makes/verify-dumps.rb
xmllint --xpath '/fb' target/fb/pages/simple.xml > /dev/null
xmllint --xpath '/*[local-name()="svg" and namespace-uri()="http://www.w3.org/2000/svg"]' \
    target/fb/pages/simple-badge.svg > /dev/null
