# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require_relative '../test__helper'

class TestMakefileTidy < Minitest::Test
  def test_accepts_warnings_and_rejects_a_validator_that_could_not_run
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[bin tests target/html target/output/sample].map { |p| File.join(dir, p) })
      %w[sample.html sample-vitals.html].each do |name|
        File.write(File.join(dir, 'target/output/sample', name), '<html><body/></html>')
      end
      File.write(File.join(dir, 'target/output/sample/sample-badge.svg'), '<svg/>')
      File.write(File.join(dir, 'tests/sample.yml'), "- xpaths: /html/body\n")
      File.write(File.join(dir, 'bin/tidy'), "#!/bin/sh\nexit \"$TIDY_STATUS\"\n")
      FileUtils.chmod(0o755, File.join(dir, 'bin/tidy'))
      command = ['make', '-C', dir, '-o', 'target/output/sample', 'target/html/sample.html']
      env = { 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" }
      [1, 127].each do |code|
        FileUtils.rm_f(File.join(dir, 'target/html/sample.html'))
        stdout, stderr, status = Open3.capture3(env.merge('TIDY_STATUS' => code.to_s), *command)
        if code == 1
          assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
        else
          refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
        end
      end
    end
  end
end
