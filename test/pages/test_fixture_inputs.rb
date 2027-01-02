# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestFixtureInputs < Minitest::Test
  def test_docker_and_local_reports_render_the_same_unmodified_fixture
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.cp_r(File.join(__dir__, '../../makes'), dir)
      FileUtils.mkdir_p(%w[bin tests target/fb].map { |sub| File.join(dir, sub) })
      File.write(File.join(dir, 'tests/simple.yml'), '')
      File.write(File.join(dir, 'html-minifier-config.json'), '{}')
      File.write(File.join(dir, 'target/docker-image.txt'), 'test-image')
      input = File.join(dir, 'target/fb/simple.fb')
      File.write(input, "imported data\n")
      script(dir, 'entry.sh', <<~SH)
        set -eu
        test "$(basename "${INPUT_FACTBASE}")" = simple.fb
        mkdir -p "${INPUT_OUTPUT}"
        cp "${INPUT_FACTBASE}" "${INPUT_OUTPUT}/raw.txt"
        echo 'local enrichment' >> "${INPUT_FACTBASE}"
      SH
      script(dir, 'bin/docker', <<~SH)
        set -eu
        if [ "$1" = image ] && [ "$2" = inspect ]; then exit 0; fi
        work=''
        while [ "$#" -gt 0 ]; do
          if [ "$1" = -v ] && [[ "$2" = *:/work ]]; then work="${2%:/work}"; fi
          shift
        done
        cp "${work}/simple.fb" docker-raw.txt
        echo 'container enrichment' >> "${work}/simple.fb"
      SH
      command = [
        'make', '-C', dir, 'XSLS=', '-o', 'target/fb/simple.fb', '-o', 'target/docker-image.txt',
        '-o', 'target/css/main.css', '-o', 'target/js/test.js', '-o', 'target/saxon.jar'
      ]
      %w[entry target/output/simple].each do |target|
        out, err, status = Open3.capture3({ 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" }, *command, target)
        assert_predicate(status, :success?, "#{out}\n#{err}")
      end
      assert_equal("imported data\n", File.read(File.join(dir, 'target/output/simple/raw.txt')))
      assert_equal("imported data\n", File.read(File.join(dir, 'docker-raw.txt')))
      assert_equal("imported data\n", File.read(input))
    end
  end

  private

  def script(dir, name, content)
    path = File.join(dir, name)
    File.write(path, "#!/usr/bin/env bash\n#{content}")
    FileUtils.chmod(0o755, path)
  end
end
