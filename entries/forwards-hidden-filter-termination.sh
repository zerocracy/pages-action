#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

SELF=$1

touch test.fb
printf '#!/usr/bin/env bash\nexit 0\n' > judges.sh
cat > bundle <<'STUB'
#!/usr/bin/env bash
exec ruby - "$@" <<'RUBY'
abort 'unexpected command' unless ARGV.take(3) == ['exec', 'ruby', '-rfactbase']
trap('TERM') do
  File.write('stopped.txt', 'stopped')
  exit(143)
end
File.write('filter.pid', Process.pid)
sleep 5
File.write('finished.txt', 'finished')
RUBY
STUB
chmod a+x judges.sh bundle

env "PATH=$(pwd):${PATH}" "GITHUB_WORKSPACE=$(pwd)" \
  "JUDGES=$(pwd)/judges.sh" \
  'LATEST_VERSION=0.0.0' \
  'INPUT_FACTBASE=test.fb' \
  'INPUT_OUTPUT=output' \
  'INPUT_HIDDEN=_id,_time,_version' \
  'INPUT_VERBOSE=false' \
  "${SELF}/entry.sh" "${SELF}" > log.txt 2>&1 &
entry=$!
for _ in $(seq 1 100); do
    if [ -s filter.pid ]; then
        break
    fi
    sleep 0.1
done
test -s filter.pid
kill -TERM "${entry}"
code=0
wait "${entry}" || code=$?
test "${code}" -eq 143
test -e stopped.txt
test ! -e finished.txt
if kill -0 "$(cat filter.pid)" 2>/dev/null; then
    exit 1
fi
test -z "$(find output -mindepth 1 -print -quit)"
