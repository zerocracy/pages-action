#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -eu -o pipefail
SELF=$1
mkdir -p bin output
touch source.fb
echo previous > output/source-vitals.html
cat > bin/judges <<'SH'
#!/usr/bin/env bash
if [ "$1" = 'print' ]; then printf '<fb/>' > "${@: -1}"; fi
SH
cat > bin/java <<'RUBY'
#!/usr/bin/env ruby
stage =
  if File.basename($PROGRAM_NAME) == 'html-minifier'
    'minifier'
  elsif ARGV.any? { |arg| arg.end_with?('/badge.xsl') }
    'badge'
  else
    'vitals'
  end
if ENV.fetch('RENDER_STAGE') == stage
  trap('TERM') { File.write('stopped', stage); exit(143) }
  File.write('ready', stage)
  sleep 4
  File.write('completed', stage)
end
output = ARGV.find { |arg| arg.start_with?('-o:') }
File.write(output.delete_prefix('-o:'), 'rendered') if output
RUBY
chmod a+x bin/java bin/judges
ln -s java bin/html-minifier
for stage in vitals minifier badge; do
    rm -f ready stopped completed
    env PATH="$(pwd)/bin:${PATH}" JUDGES="$(pwd)/bin/judges" \
        GITHUB_WORKSPACE="$(pwd)" INPUT_FACTBASE=source.fb INPUT_OUTPUT=output \
        INPUT_VERBOSE=false INPUT_ADLESS=true LATEST_VERSION=0.0.0 RENDER_STAGE="${stage}" \
        "${SELF}/entry.sh" "${SELF}" > entry.log 2>&1 &
    entry=$!
    for _ in $(seq 1 100); do
        if [ -s ready ]; then
            break
        fi
        sleep 0.1
    done
    if [ ! -s ready ]; then
        kill -TERM "${entry}" 2>/dev/null || true
        wait "${entry}" || true
        cat entry.log
        exit 1
    fi
    kill -TERM "${entry}"
    code=0
    wait "${entry}" || code=$?
    test "${code}" -eq 143
    if [ ! -f stopped ]; then
        echo "The ${stage} renderer did not receive TERM" >&2
        exit 1
    fi
    test "$(cat stopped)" = "${stage}"
    test ! -f completed
    test "$(cat output/source-vitals.html)" = previous
    test -z "$(find output -name '.pages-action.*' -print -quit)"
    echo "${stage} stopped and the previous output was preserved"
done
