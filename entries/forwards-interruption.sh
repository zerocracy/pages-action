#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -ex -o pipefail

SELF=$1

touch test.fb
cat > judges.sh << 'STUB'
#!/usr/bin/env ruby
exit unless ARGV.include?(ENV.fetch('STAGE'))
trap('TERM') { File.write('stopped.txt', 'stopped'); exit(143) }
File.write('judges.pid', Process.pid)
sleep 5
File.write('finished.txt', 'finished')
STUB
chmod a+x judges.sh

# Job control keeps SIGINT at its default in the background job, which a
# non-interactive Bash would otherwise ignore, and no trap could undo it.
set -m
for stage in --version update; do
    rm -f judges.pid stopped.txt finished.txt
    env "STAGE=${stage}" "GITHUB_WORKSPACE=$(pwd)" \
      "JUDGES=$(pwd)/judges.sh" \
      'LATEST_VERSION=0.0.0' \
      'INPUT_FACTBASE=test.fb' \
      'INPUT_OUTPUT=output' \
      'INPUT_VERBOSE=false' \
      "${SELF}/entry.sh" "${SELF}" > log.txt 2>&1 &
    entry=$!
    for _ in $(seq 1 100); do
      if [ -s judges.pid ]; then
        break
      fi
      sleep 0.1
    done
    test -s judges.pid
    kill -INT "${entry}"
    code=0
    wait "${entry}" || code=$?
    test "${code}" -eq 130
    test -e stopped.txt
    test ! -e finished.txt
    if kill -0 "$(cat judges.pid)" 2>/dev/null; then
      exit 1
    fi
done
