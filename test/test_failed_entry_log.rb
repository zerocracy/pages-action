# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require_relative 'test__helper'

class TestFailedEntryLog < Minitest::Test
  def test_streams_the_exact_bytes_of_a_failed_entry
    Dir.mktmpdir do |dir|
      %w[makes entries].each { |folder| Dir.mkdir(File.join(dir, folder)) }
      harness = File.join(dir, 'makes/entries.sh')
      FileUtils.cp(File.expand_path('../makes/entries.sh', __dir__), harness)
      entry = File.join(dir, 'entries/fail.sh')
      File.write(entry, "#!/bin/sh\ncat \"$1/payload\"\nexit 1\n")
      File.chmod(0o755, entry)
      ['-n', "last line\n\n", "A\0B\n", ''].each do |payload|
        File.binwrite(File.join(dir, 'payload'), payload)
        report, status = Open3.capture2e('bash', harness)
        refute_predicate(status, :success?)
        label = payload.empty? ? 'the log is empty' : 'here is the log:'
        assert_equal("❌ fail.sh failed, #{label}\n#{payload}".b, report.b)
        assert_equal(payload.b, File.binread(File.join(dir, 'target/entries-logs/fail.sh.txt')))
      end
    end
  end
end
