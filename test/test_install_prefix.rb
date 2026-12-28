# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestInstallPrefix < Minitest::Test
  def test_installs_lint_dependencies_inside_a_checkout_nested_in_another_npm_project
    npm, status = Open3.capture2('sh', '-c', 'command -v npm')
    assert_predicate(status, :success?)
    Dir.mktmpdir do |parent|
      checkout = File.join(parent, 'checkout')
      fixture = File.join(parent, 'fixture')
      bin = File.join(parent, 'bin')
      [checkout, fixture, bin].each { |dir| FileUtils.mkdir_p(dir) }
      checker = File.join(parent, 'checker')
      FileUtils.mkdir_p(checker)
      File.write(File.join(checker, 'package.json'), { name: 'vnu-jar', version: '1.0.0' }.to_json)
      package = 'pages-lint-fixture'
      File.write(File.join(parent, 'package.json'), { name: 'host-project', private: true }.to_json)
      File.write(File.join(fixture, 'package.json'), { name: package, version: '1.0.0' }.to_json)
      %w[bundle tidy brew].each { |tool| stub(bin, tool, 'exit 0') }
      stub(bin, 'npm', <<~SH)
        args=()
        for arg in "$@"; do
          case "$arg" in
            -g) exit 0 ;;
            @eslint/js@*) args+=("file:${FIXTURE}") ;;
            vnu-jar@*) args+=("file:#{checker}") ;;
            *) args+=("$arg") ;;
          esac
        done
        exec "${REAL_NPM}" --offline --install-links --ignore-scripts --no-audit --no-fund "${args[@]}"
      SH
      vars = { 'PATH' => "#{bin}:#{ENV.fetch('PATH')}", 'REAL_NPM' => npm.strip, 'FIXTURE' => fixture }
      installer = File.expand_path('../makes/install.sh', __dir__)
      out, err, status = Open3.capture3(vars, 'bash', installer, chdir: checkout)
      assert_predicate(status, :success?, "#{out}\n#{err}")
      assert_path_exists(File.join(checkout, 'node_modules', package, 'package.json'))
      refute_path_exists(File.join(parent, 'node_modules', package))
      assert_path_exists(File.join(checkout, 'node_modules', 'vnu-jar', 'package.json'))
      refute_path_exists(File.join(parent, 'node_modules', 'vnu-jar'))
    end
  end

  private

  def stub(dir, name, content)
    path = File.join(dir, name)
    File.write(path, "#!/usr/bin/env bash\n#{content}\n")
    FileUtils.chmod(0o755, path)
  end
end
