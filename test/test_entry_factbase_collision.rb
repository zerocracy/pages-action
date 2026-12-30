# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntryFactbaseCollision < Minitest::Test
  def test_preserves_an_input_factbase_named_like_its_generated_dump
    with_entry do |dir|
      File.write(File.join(dir, 'data.xml'), 'original factbase')
      stdout, stderr, status = publish(dir, 'data.xml', '.')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_includes(stderr, 'input factbase')
      assert_equal('original factbase', File.read(File.join(dir, 'data.xml')))
      FileUtils.mkdir_p(File.join(dir, 'pages'))
      File.symlink('../data.xml', File.join(dir, 'pages/data.xml'))
      stdout, stderr, status = publish(dir, 'data.xml', 'pages')
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_equal("<fb/>\n", File.read(File.join(dir, 'pages/data.xml')))
      assert_equal('original factbase', File.read(File.join(dir, 'data.xml')))
    end
  end

  def test_preserves_every_link_in_the_relative_factbase_chain
    with_entry do |dir|
      File.write(File.join(dir, 'real.fb'), 'original factbase')
      File.symlink('real.fb', File.join(dir, 'report.json'))
      File.symlink('report.json', File.join(dir, 'report.fb'))
      stdout, stderr, status = publish(dir, 'report.fb', '.')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_includes(stderr, 'report.json')
      assert_equal('real.fb', File.readlink(File.join(dir, 'report.json')))
      assert_equal('original factbase', File.read(File.join(dir, 'report.fb')))
    end
  end

  def test_preserves_an_input_link_named_like_the_vitals_summary
    with_entry do |dir|
      File.write(File.join(dir, 'report-vitals.json'), 'original factbase')
      File.symlink('report-vitals.json', File.join(dir, 'report.fb'))
      stdout, stderr, status = publish(dir, 'report.fb', '.')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_includes(stderr, 'report-vitals.json')
      assert_equal('original factbase', File.read(File.join(dir, 'report.fb')))
    end
  end

  def test_resolves_absolute_targets_and_symlinked_output_directories
    with_entry do |dir|
      FileUtils.mkdir_p(File.join(dir, 'published'))
      File.symlink('published', File.join(dir, 'pages'))
      File.write(File.join(dir, 'real.fb'), 'original factbase')
      pointer = File.join(dir, 'published/report.json')
      File.symlink('../real.fb', pointer)
      File.symlink(pointer, File.join(dir, 'report.fb'))
      stdout, stderr, status = publish(dir, 'report.fb', 'pages')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_includes(stderr, 'report.json')
      assert_equal('../real.fb', File.readlink(pointer))
      assert_equal('original factbase', File.read(File.join(dir, 'report.fb')))
    end
  end

  def test_preserves_a_newline_in_a_relative_symlink_target
    with_entry do |dir|
      File.write(File.join(dir, "real.fb\n"), 'original factbase')
      File.symlink("real.fb\n", File.join(dir, 'report.fb'))
      stdout, stderr, status = publish(dir, 'report.fb', 'pages')
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_equal('original factbase', File.read(File.join(dir, 'report.fb')))
      assert_path_exists(File.join(dir, 'pages/report.xml'))
    end
  end

  private

  def publish(dir, input, output)
    env = {
      'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}", 'GITHUB_WORKSPACE' => dir, 'GITHUB_STEP_SUMMARY' => '',
      'JUDGES' => 'judges', 'LATEST_VERSION' => '0.0.0', 'INPUT_FACTBASE' => input, 'INPUT_OUTPUT' => output,
      'INPUT_VERBOSE' => 'false'
    }
    Open3.capture3(env, 'bash', File.expand_path('../entry.sh', __dir__), dir)
  end

  def with_entry
    Dir.mktmpdir do |dir|
      FileUtils.ln_s(File.expand_path('../makes', __dir__), File.join(dir, 'makes'))
      %w[bin target/css target/js].each { |path| FileUtils.mkdir_p(File.join(dir, path)) }
      %w[target/css/main.css target/js/main.js].each { |path| File.write(File.join(dir, path), '') }
      {
        'judges' => 'if [[ " $* " == *" print "* ]]; then echo "<fb/>" > "${@: -1}"; fi',
        'java' => 'for arg; do case "$arg" in -o:*) echo rendered > "${arg#-o:}";; esac; done',
        'html-minifier' => 'exit 0', 'bundle' => 'echo " * fbe (0.49.1)"'
      }.each do |name, script|
        stub = File.join(dir, 'bin', name)
        File.write(stub, "#!/usr/bin/env bash\n#{script}\n")
        FileUtils.chmod(0o755, stub)
      end
      yield(dir)
    end
  end
end
