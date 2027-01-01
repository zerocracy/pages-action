#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -ex -o pipefail

SELF=$1

touch .fb
cat > judges.sh << 'STUB'
#!/usr/bin/env bash
if [ "$1" = '--version' ]; then
  exit 0
fi
exit 1
STUB
chmod a+x judges.sh

run_entry() {
  env "GITHUB_WORKSPACE=$(pwd)" \
    "JUDGES=$(pwd)/judges.sh" \
    'LATEST_VERSION=0.0.0' \
    'INPUT_OUTPUT=output' \
    'INPUT_VERBOSE=false' \
    "${SELF}/entry.sh" "${SELF}" > log.txt 2>&1 || true
}

run_entry
grep -Fx 'Auto-detected factbase: .fb' log.txt
grep -Fx "The factbase name is: 'factbase'" log.txt

(
    shopt -u dotglob
    shopt -s failglob
    export BASHOPTS
    run_entry
    grep -Fx 'Auto-detected factbase: .fb' log.txt
)

(
    touch backup.FB
    shopt -s nocaseglob
    export BASHOPTS
    run_entry
    grep -Fx 'Auto-detected factbase: .fb' log.txt
)

shopt -s dotglob
export BASHOPTS
run_entry
grep -Fx 'Auto-detected factbase: .fb' log.txt

touch .stats.fb
run_entry
grep -Fx 'ERROR: Multiple .fb files found in the current directory:' log.txt
