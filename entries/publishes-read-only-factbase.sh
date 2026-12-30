#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -ex -o pipefail

SELF=$1
export BUNDLE_GEMFILE="${SELF}/Gemfile"
bundle exec judges eval demo.fb "
    f = \$fb.insert
    f.what = 'assessment'
    f.when = Time.utc(2024, 7, 1)
    f.text = 'Release candidate ready.'
" > /dev/null
chmod 444 demo.fb
if [ -w demo.fb ]; then
    echo 'This test requires a user that cannot write a file with mode 0444.'
    exit 0
fi
sha256sum demo.fb > checksum

env "GITHUB_WORKSPACE=${PWD}" INPUT_FACTBASE=demo.fb INPUT_OUTPUT=reports \
    INPUT_OPTIONS=testing=yes INPUT_TODAY=2024-07-05T00:00:00Z \
    "${SELF}/entry.sh"

sha256sum -c checksum
diff <(find reports -mindepth 1 -printf '%P\n' | LC_ALL=C sort) \
    <(printf '%s\n' demo.yaml demo.xml demo.json demo.html demo-vitals.html demo-vitals.json demo-badge.svg | LC_ALL=C sort)
grep -Fq 'Release candidate ready.' reports/demo-vitals.html
