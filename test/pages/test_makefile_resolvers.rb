# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestMakefileResolvers < Minitest::Test
  def test_upgrading_the_resolver_keeps_only_the_configured_pair_on_the_renderer_classpath
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      target = File.join(dir, 'target')
      Dir.mkdir(target)
      %w[xmlresolver-6.1.0-sources.jar other.jar].each do |name|
        File.write(File.join(target, name), 'previous')
      end
      File.write(File.join(dir, 'wget'), <<~SH)
        #!/usr/bin/env bash
        while [ "$#" -gt 0 ]; do
          if [ "$1" = '-O' ]; then echo current > "$2"; exit; fi
          shift
        done
        exit 1
      SH
      FileUtils.chmod(0o755, File.join(dir, 'wget'))
      env = { 'HOME' => dir, 'PATH' => "#{dir}:#{ENV.fetch('PATH')}" }
      2.times do
        File.write(File.join(target, 'xmlresolver-6.1.0.jar'), 'previous')
        File.write(File.join(target, 'xmlresolver-6.1.0-data.jar'), 'previous')
        out, status = Open3.capture2e(env, 'make', '-j2', 'target/saxon.jar', chdir: dir)
        assert_predicate(status, :success?, out)
        assert_equal(
          %w[other.jar saxon.jar xmlresolver-6.1.0-sources.jar xmlresolver-6.1.1-data.jar xmlresolver-6.1.1.jar],
          Dir.children(target).sort
        )
      end
    end
  end
end
