# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestMakefileVerify < Minitest::Test
  def test_verifies_generated_files_when_invoked_alone_or_in_parallel
    [%w[verify], %w[entry verify]].each do |targets|
      fixture do |dir|
        stdout, stderr, status = run_make(dir, targets)
        assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
        assert_path_exists(File.join(dir, 'verified'))
        assert_equal("run\n", File.read(File.join(dir, 'docker-calls')))
      end
    end
  end

  def test_rebuilds_an_image_that_was_pruned_while_its_stamp_was_left_in_place
    fixture do |dir|
      files = %w[Dockerfile entry.sh Gemfile Gemfile.lock html-minifier-config.json eslint.config.js .stylelintrc.json]
      files.each { |path| File.write(File.join(dir, path), '') }
      File.write(File.join(dir, 'target/docker-image.txt'), "pruned-image\n")
      stdout, stderr, status = run_make(dir, %w[entry])
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_equal("build\nrun\n", File.read(File.join(dir, 'docker-calls')))
      assert_equal("probe-image\n", File.read(File.join(dir, 'target/docker-image.txt')))
    end
  end

  def test_dry_run_does_not_inspect_or_run_docker_and_preserves_previous_outputs
    fixture do |dir|
      pages = File.join(dir, 'target/fb/pages')
      FileUtils.mkdir_p(pages)
      marker = File.join(pages, 'simple-badge.svg')
      File.write(marker, 'previous badge')
      File.write(File.join(dir, 'target/docker-image.txt'), "pruned-image\n")
      stdout, stderr, status = run_make(dir, %w[-n entry])
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      refute_path_exists(File.join(dir, 'docker-inspections'))
      refute_path_exists(File.join(dir, 'docker-calls'))
      assert_equal('previous badge', File.read(marker))
    end
  end

  def test_does_not_verify_stale_files_after_generation_fails
    fixture do |dir|
      FileUtils.mkdir_p(File.join(dir, 'target/fb/pages'))
      %w[-vitals.html .html .xml .json .yaml].each do |suffix|
        File.write(File.join(dir, "target/fb/pages/simple#{suffix}"), '')
      end
      stdout, stderr, status = run_make(dir, %w[verify], 'PROBE_FAIL' => 'yes')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      refute_path_exists(File.join(dir, 'verified'))
    end
  end

  def test_rejects_a_missing_badge_even_when_a_previous_run_published_one
    fixture do |dir|
      pages = File.join(dir, 'target/fb/pages')
      FileUtils.mkdir_p(pages)
      File.write(File.join(pages, 'simple-badge.svg'), '<svg/>')
      other = File.join(pages, 'other-badge.svg')
      File.write(other, '<svg/>')
      stdout, stderr, status = run_make(dir, %w[verify], 'PROBE_SKIP' => '-badge.svg')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      refute_path_exists(File.join(dir, 'verified'))
      assert_path_exists(other)
    end
  end

  def test_rejects_a_docker_run_that_omits_the_badge
    fixture do |dir|
      stdout, stderr, status = run_make(dir, %w[verify], 'PROBE_SKIP' => '-badge.svg')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      refute_path_exists(File.join(dir, 'verified'))
    end
  end

  def test_rejects_a_docker_run_that_leaves_an_empty_badge
    fixture do |dir|
      stdout, stderr, status = run_make(dir, %w[verify], 'PROBE_EMPTY' => '-badge.svg')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      refute_path_exists(File.join(dir, 'verified'))
    end
  end

  def test_rejects_json_and_yaml_describing_different_facts
    fixture do |dir|
      stdout, stderr, status = run_make(dir, %w[verify], 'PROBE_YAML' => '- what: award')
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_includes(stderr, 'different facts')
      refute_path_exists(File.join(dir, 'verified'))
    end
  end

  def test_rejects_invalid_or_empty_snapshots
    [
      { 'PROBE_JSON' => '[{' }, { 'PROBE_YAML' => '- [' },
      { 'PROBE_YAML' => "- what: work\n---\n- what: extra" },
      { 'PROBE_JSON' => '[]', 'PROBE_YAML' => '[]' },
      { 'PROBE_JSON' => '[42]', 'PROBE_YAML' => '- 42' }
    ].each do |env|
      fixture do |dir|
        stdout, stderr, status = run_make(dir, %w[verify], env)
        refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
        refute_path_exists(File.join(dir, 'verified'))
      end
    end
  end

  def test_rejects_truncated_xml_and_a_badge_without_the_svg_namespace
    { '.xml' => '<fb>', '-badge.svg' => '<svg/>' }.each do |suffix, content|
      fixture do |dir|
        env = { 'PROBE_REPLACE' => suffix, 'PROBE_CONTENT' => content }
        stdout, stderr, status = run_make(dir, %w[verify], env)
        refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
        refute_path_exists(File.join(dir, 'verified'))
      end
    end
  end

  def test_resolves_timestamps_shared_by_two_facts
    fixture do |dir|
      env = {
        'PROBE_JSON' => '[{"when":"2024-07-01 00:00:00 UTC"},{"when":"2024-07-01 00:00:00 UTC"}]',
        'PROBE_YAML' => "- when: &stamp 2024-07-01 00:00:00 Z\n- when: *stamp"
      }
      stdout, stderr, status = run_make(dir, %w[verify], env)
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_path_exists(File.join(dir, 'verified'))
    end
  end

  def test_compares_yaml_times_with_their_json_representation
    fixture do |dir|
      env = { 'PROBE_JSON' => '[{"when":"2024-07-01 00:00:00 UTC"}]', 'PROBE_YAML' => '- when: 2024-07-01 00:00:00 Z' }
      stdout, stderr, status = run_make(dir, %w[verify], env)
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_path_exists(File.join(dir, 'verified'))
    end
  end

  private

  def run_make(dir, targets, env = {})
    Open3.capture3(
      { 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" }.merge(env),
      'make', '-C', dir, '-j2', '-o', 'target/docker-image.txt', '-o', 'target/fb/simple.fb', *targets
    )
  end

  def fixture
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.cp_r(File.join(__dir__, '../../makes'), dir)
      FileUtils.mkdir_p(%w[bin target/fb].map { |path| File.join(dir, path) })
      File.write(File.join(dir, 'target/docker-image.txt'), "probe-image\n")
      File.write(File.join(dir, 'target/fb/simple.fb'), '')
      File.open(File.join(dir, 'makes/verify.sh'), 'a') { |file| file.puts('touch verified') }
      File.write(
        File.join(dir, 'bin/docker'),
        <<~SH
          #!/usr/bin/env bash
          set -eu
          if [ "$1" = image ] && [ "$2" = inspect ]; then
            echo "$3" >> docker-inspections
            test "$3" = probe-image
            exit
          fi
          echo "$1" >> docker-calls
          if [ "$1" = build ]; then
            while [ "$1" != --iidfile ]; do shift; done
            echo probe-image > "$2"
            exit
          fi
          test "${@: -1}" != pruned-image
          test "${PROBE_FAIL:-no}" != yes
          sleep 0.1
          mkdir -p target/fb/pages
          json='[{"what":"work"}]'
          yaml='- what: work'
          for suffix in -vitals.html -badge.svg .html .xml .json .yaml; do
            test "$suffix" != "${PROBE_SKIP:-}" || continue
            if [ "$suffix" = "${PROBE_EMPTY:-}" ]; then
              : > "target/fb/pages/simple${suffix}"
            elif [ "$suffix" = "${PROBE_REPLACE:-}" ]; then
              echo "$PROBE_CONTENT" > "target/fb/pages/simple${suffix}"
            elif [ "$suffix" = -badge.svg ]; then
              echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > target/fb/pages/simple-badge.svg
            elif [ "$suffix" = .xml ]; then
              echo '<fb/>' > target/fb/pages/simple.xml
            elif [ "$suffix" = .json ]; then
              echo "${PROBE_JSON:-$json}" > target/fb/pages/simple.json
            elif [ "$suffix" = .yaml ]; then
              echo "${PROBE_YAML:-$yaml}" > target/fb/pages/simple.yaml
            else
              echo generated > "target/fb/pages/simple${suffix}"
            fi
          done
        SH
      )
      FileUtils.chmod(0o755, File.join(dir, 'bin/docker'))
      yield(dir)
    end
  end
end
