# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestJudgesCommand < Minitest::Test
  def test_dispatches_executable_paths_and_commands_with_arguments
    Dir.mktmpdir do |dir|
      tools = File.join(dir, 'judge tools')
      work = File.join(dir, 'report')
      FileUtils.mkdir_p([tools, work])
      File.write(File.join(work, 'test.fb'), '')
      binary = File.join(tools, 'probe')
      File.write(binary, <<~SH)
        #!/usr/bin/env bash
        if [ "$1" = 'literal-*' ]; then
          if [ "$2" != '$(pwd)' ]; then exit 90; fi
          shift 2
        fi
        echo "$1" >> "$CALLS"
        if [ "$1" = update ]; then exit 17; fi
      SH
      File.chmod(0o755, binary)
      bundle = File.join(tools, 'bundle')
      File.write(bundle, <<~SH)
        #!/usr/bin/env bash
        if [ "$1" != exec ] || [ "$2" != judges ]; then exit 91; fi
        shift 2
        exec probe "$@"
      SH
      File.chmod(0o755, bundle)
      multiline = File.join(tools, "line\nbreak")
      File.link(binary, multiline)
      File.link(binary, File.join(dir, 'local-probe'))
      [dir, work].each { |location| File.write(File.join(location, 'literal-match'), '') }
      logs = File.join(dir, 'calls')
      action = File.expand_path('..', __dir__)
      commands = [
        binary, 'judge tools/probe', multiline, 'env probe', "env\nprobe", "probe\nliteral-*\t$(pwd)",
        './local-probe literal-* $(pwd)', nil
      ]
      commands.each do |command|
        File.write(logs, '')
        out, status = Open3.capture2e(
          {
            'JUDGES' => command, 'CALLS' => logs, 'PATH' => "#{tools}:#{ENV.fetch('PATH')}",
            'GITHUB_WORKSPACE' => work, 'INPUT_FACTBASE' => 'test.fb', 'INPUT_OUTPUT' => 'output',
            'LATEST_VERSION' => 'test'
          },
          File.join(action, 'entry.sh'), action, chdir: dir
        )
        assert_equal(17, status.exitstatus, out)
        assert_equal(%w[--version print print print print update], File.readlines(logs, chomp: true), out)
      end
    end
  end
end
