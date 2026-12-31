# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntries < Minitest::Test
  def test_rejects_a_missing_entries_directory
    with_entries do |base|
      FileUtils.remove_entry(File.join(base, 'entries'))
      out, status = run_entries(base)
      refute_predicate(status, :success?, out)
    end
  end

  def test_an_entry_reading_standard_input_does_not_consume_the_remaining_entry_paths
    with_entries do |base|
      names = %w[one two three]
      names.each { |name| write_script(base, "entries/#{name}.sh", "cat >/dev/null; echo #{name}") }
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      names.each do |name|
        path = File.join(base, "target/entries-logs/#{name}.sh.txt")
        assert_path_exists(path, out)
        assert_equal(name, File.read(path).strip)
      end
    end
  end

  def test_hides_the_callers_hyphenated_token_from_each_entry
    with_entries do |base|
      write_script(base, 'entries/pass.sh', 'if printenv INPUT_GITHUB-TOKEN; then exit 1; fi')
      out, status = run_entries(base, 'INPUT_GITHUB-TOKEN' => 'dummy')
      assert_predicate(status, :success?, out)
    end
  end

  def test_an_overlapping_run_leaves_the_active_workspace_and_log_untouched
    with_entries do |base|
      write_script(base, 'entries/pass.sh', <<~SH)
        if [ "$SECOND_RUN" = 'yes' ]; then
          echo 'second run'
          exit 0
        fi
        echo 'first run'
        touch marker
        SECOND_RUN=yes bash "$1/makes/entries.sh" > "$1/second.txt" 2>&1 && exit 13
        test -f marker
      SH
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      assert_includes(File.read(File.join(base, 'second.txt')), 'already running')
      log = File.join(base, 'target/entries-logs/pass.sh.txt')
      assert_equal("first run\n", File.read(log))
      out, status = run_entries(base, { 'SECOND_RUN' => 'yes' })
      assert_predicate(status, :success?, out)
      assert_equal("second run\n", File.read(log))
    end
  end

  def test_a_background_child_cannot_hold_the_runner_lock
    with_entries do |base|
      write_script(base, 'entries/pass.sh', 'sleep 5 >/dev/null 2>&1 &')
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      write_script(base, 'entries/pass.sh', 'exit 0')
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
    end
  end

  def test_propagates_a_discovery_failure
    with_entries do |base|
      write_script(base, 'bin/find', '/usr/bin/find "$@"; exit 13')
      out, status = run_entries(base, { 'PATH' => "#{base}/bin:#{ENV.fetch('PATH')}" })
      refute_predicate(status, :success?, out)
    end
  end

  def test_rejects_an_entries_directory_without_shell_tests
    with_entries do |base|
      File.unlink(File.join(base, 'entries/pass.sh'))
      File.write(File.join(base, 'entries/README.md'), 'Test fixtures')
      out, status = run_entries(base)
      refute_predicate(status, :success?, out)
      assert_includes(out, 'No entry scripts found')
    end
  end

  def test_auto_detection_ignores_action_inputs_exported_by_the_caller
    with_entries do |base|
      %w[entry.sh entries/auto-detects-hidden-factbase.sh].each do |script|
        FileUtils.cp(File.join(__dir__, '..', script), File.join(base, script), preserve: true)
      end
      out, status = run_entries(base, 'INPUT_FACTBASE' => 'other.fb', 'INPUT_URL' => 'invalid')
      assert_predicate(status, :success?, out)
      log = File.read(File.join(base, 'target/entries-logs/auto-detects-hidden-factbase.sh.txt'))
      assert_includes(log, 'Auto-detected factbase: .stats.fb')
    end
  end

  def test_runs_in_a_checkout_with_quotes_and_spaces
    with_entries('entries-"quoted" ') do |base|
      write_script(base, 'entries/pass.sh', 'pwd; printf "%s\n" "$1"')
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      log = File.read(File.join(base, 'target/entries-logs/pass.sh.txt'))
      assert_equal("#{base}/target/pass.sh\n#{base}\n", log)
    end
  end

  def test_runs_nested_entries_with_their_own_work_directories_and_logs
    with_entries do |base|
      write_script(base, 'entries/nested/pass.sh', 'pwd')
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      log = File.read(File.join(base, 'target/entries-logs/nested/pass.sh.txt'))
      assert_equal("#{base}/target/nested/pass.sh\n", log)
      assert_equal(1, out.scan('👍🏻 pass.sh passed').size, out)
    end
  end

  def test_reports_a_nested_failure_when_a_root_entry_has_the_same_name
    with_entries do |base|
      write_script(base, 'entries/nested/pass.sh', 'echo nested-failure; exit 7')
      out, status = run_entries(base)
      refute_predicate(status, :success?, out)
      assert_includes(out, 'nested-failure')
      assert_includes(out, 'nested/pass.sh failed')
    end
  end

  def test_preserves_newlines_and_spaces_in_entry_names
    with_entries do |base|
      name = "entries/name with\nnewline.sh"
      write_script(base, name, 'echo unusual-name')
      out, status = run_entries(base)
      assert_predicate(status, :success?, out)
      log = File.join(base, "target/entries-logs/#{name.delete_prefix('entries/')}.txt")
      assert_equal("unusual-name\n", File.read(log))
    end
  end

  private

  def with_entries(prefix = 'entries-')
    Dir.mktmpdir do |tmp|
      base = File.join(tmp, prefix)
      FileUtils.mkdir_p(File.join(base, 'makes'))
      base = File.realpath(base)
      FileUtils.cp(File.join(__dir__, '../makes/entries.sh'), File.join(base, 'makes/entries.sh'))
      write_script(base, 'entries/pass.sh', 'exit 0')
      yield(base)
    end
  end

  def write_script(base, name, body)
    path = File.join(base, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#!/usr/bin/env bash\n#{body}\n")
    FileUtils.chmod(0o755, path)
  end

  def run_entries(base, env = {})
    Open3.capture2e(env, 'bash', File.join(base, 'makes/entries.sh'), chdir: base)
  end
end
