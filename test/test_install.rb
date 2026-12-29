# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestInstall < Minitest::Test
  def test_installs_missing_tidy_directly_for_root_and_via_sudo_for_other_users
    Dir.mktmpdir do |dir|
      stub(dir, 'uname', 'echo Linux')
      FileUtils.ln_s('/usr/bin/tr', File.join(dir, 'tr'))
      %w[bundle npm].each { |name| stub(dir, name, 'exit 0') }
      stub(dir, 'id', 'echo "$TEST_UID"')
      stub(dir, 'apt-get', 'echo "apt-get $*" >> calls')
      run_install(dir, '0')
      assert_equal(["apt-get install -y tidy\n"], File.readlines(File.join(dir, 'calls')))
      File.write(File.join(dir, 'calls'), '')
      stub(dir, 'sudo', 'echo "sudo $*" >> calls; exec "$@"')
      run_install(dir, '1000')
      expected = ["sudo apt-get install -y tidy\n", "apt-get install -y tidy\n"]
      assert_equal(expected, File.readlines(File.join(dir, 'calls')))
      File.write(File.join(dir, 'calls'), '')
      stub(dir, 'tidy', 'exit 0')
      run_install(dir, '1000')
      assert_empty(File.read(File.join(dir, 'calls')))
    end
  end

  private

  def run_install(dir, uid)
    installer = File.expand_path('../makes/install.sh', __dir__)
    out, err, status = Open3.capture3({ 'PATH' => dir, 'TEST_UID' => uid }, '/bin/bash', installer, chdir: dir)
    assert_predicate(status, :success?, "#{out}\n#{err}")
  end

  def stub(dir, name, source)
    path = File.join(dir, name)
    File.write(path, "#!/bin/sh\n#{source}\n")
    FileUtils.chmod(0o755, path)
  end
end
