# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require 'yaml'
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

  def test_rultor_prepares_the_node_version_used_by_the_image_before_installing_tools
    image = File.read(File.expand_path('../Dockerfile', __dir__))
    setup = image[%r{https://deb.nodesource.com/setup_\d+\.x}]
    major = setup[/\d+/]
    assert_equal([true, [setup, 'setup', 'nodejs', 'version', 'make']], provision("v#{major}.0.0"))
  end

  def test_rultor_stops_before_make_if_node_is_still_too_old_for_stylelint
    success, calls = provision('v18.20.8')
    refute(success)
    assert_equal(%w[setup nodejs version], calls.drop(1))
  end

  private

  def provision(version)
    install = YAML.safe_load_file(File.expand_path('../.rultor.yml', __dir__)).fetch('install')
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'calls')
      FileUtils.touch(file)
      stub(dir, 'mktemp', 'echo setup')
      stub(dir, 'rm', 'exit 0')
      stub(dir, 'curl', 'echo "$4" >> calls; echo "echo setup >> calls" > "$3"')
      stub(dir, 'sudo', 'case "$1" in bash|node|apt-get|make) exec "$@" ;; *) exit 0 ;; esac')
      stub(dir, 'apt-get', 'for arg; do if [ "$arg" = nodejs ]; then echo nodejs >> calls; fi; done')
      stub(dir, 'node', 'echo version >> calls; echo "$VERSION"')
      stub(dir, 'make', 'echo make >> calls')
      %w[bash grep].each do |name|
        FileUtils.ln_s(Open3.capture2('sh', '-c', "command -v #{name}").first.strip, File.join(dir, name))
      end
      shell = install.lines.map(&:strip).join(' ; ')
      _, status = Open3.capture2e({ 'PATH' => dir, 'VERSION' => version }, '/bin/bash', '-c', shell, chdir: dir)
      [status.success?, File.readlines(file, chomp: true)]
    end
  end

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
