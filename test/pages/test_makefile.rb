# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestMakefile < Minitest::Test
  def test_keeps_fixture_reports_out_of_the_workflow_step_summary
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      %w[makes target/fb target/css target/js].each { |path| FileUtils.mkdir_p(File.join(dir, path)) }
      inputs = %w[target/fb/sample.fb target/css/main.css target/js/test.js target/saxon.jar html-minifier-config.json]
      inputs.each do |f|
        File.write(File.join(dir, f), '')
      end
      %w[entry.sh makes/entries.sh].each do |file|
        path = File.join(dir, file)
        File.write(path, <<~SH)
          #!/usr/bin/env bash
          echo "$0" >> calls
          if [ -n "$GITHUB_STEP_SUMMARY" ]; then echo fixture >> "$GITHUB_STEP_SUMMARY"; fi
          if [ -n "$INPUT_OUTPUT" ]; then mkdir -p "$INPUT_OUTPUT"; fi
        SH
        FileUtils.chmod(0o755, path)
      end
      summary = File.join(dir, 'summary.md')
      File.write(summary, "Build results\n")
      out, status = Open3.capture2e(
        { 'GITHUB_STEP_SUMMARY' => summary },
        'make', '-C', dir, 'target/output/sample', 'entries', 'XSLS=', '-o', 'assets',
        '-o', 'target/fb/sample.fb', '-o', 'target/css/main.css', '-o', 'target/js/test.js', '-o', 'target/saxon.jar'
      )
      assert_predicate(status, :success?, out)
      assert_equal(2, File.readlines(File.join(dir, 'calls')).size)
      assert_equal("Build results\n", File.read(summary))
    end
  end

  def test_records_the_image_from_the_same_build_that_tags_it
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      files = %w[Dockerfile entry.sh Gemfile Gemfile.lock html-minifier-config.json eslint.config.js .stylelintrc.json]
      files.each do |f|
        File.write(File.join(dir, f), '')
      end
      docker = File.join(dir, 'bin/docker')
      File.write(docker, <<~SH)
        #!/usr/bin/env bash
        echo build >> calls
        id="sha256:$(wc -l < calls)"
        while [ "$#" -gt 0 ]; do
          if [ "$1" = '--iidfile' ]; then echo "$id" > "$2"; fi
          if [ "$1" = '-q' ]; then echo "$id"; fi
          shift
        done
      SH
      FileUtils.chmod(0o755, docker)
      stdout, stderr, status = Open3.capture3(
        { 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" }, 'make', '-C', dir, 'target/docker-image.txt'
      )
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_equal("sha256:1\n", File.read(File.join(dir, 'target/docker-image.txt')))
      assert_equal(["build\n"], File.readlines(File.join(dir, 'calls')))
    end
  end

  def test_regenerates_output_when_minifier_configuration_changes
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[target/fb target/css target/js tests sass js].map { |path| File.join(dir, path) })
      %w[
        target/fb/sample.fb tests/sample.yml target/css/main.css target/js/test.js
        target/saxon.jar sass/main.scss js/main.js tests/symbols.js
      ].each do |file|
        File.write(File.join(dir, file), '')
      end
      File.write("#{dir}/html-minifier-config.json", '{"collapseWhitespace":false}')
      File.write(
        "#{dir}/entry.sh",
        <<~SH
          #!/usr/bin/env bash
          set -e
          mkdir -p "${INPUT_OUTPUT}"
          cp html-minifier-config.json "${INPUT_OUTPUT}/used-config.json"
        SH
      )
      FileUtils.chmod(0o755, "#{dir}/entry.sh")
      before = Time.now - 120
      Dir.glob("#{dir}/**/*").select { |file| File.file?(file) }.each do |file|
        File.utime(before, before, file)
      end
      command = [
        'make', '-C', dir, 'target/output/sample', 'XSLS=',
        '-o', 'target/css/main.css', '-o', 'target/js/test.js', '-o', 'target/saxon.jar',
        '-o', 'stylelint', '-o', 'target/js/main.js'
      ]
      qbash(command, stdout: fake_loog)
      output = "#{dir}/target/output/sample"
      assert_equal('{"collapseWhitespace":false}', File.read("#{output}/used-config.json"))
      File.utime(before + 30, before + 30, output)
      File.write("#{dir}/html-minifier-config.json", '{"collapseWhitespace":true}')
      File.utime(before + 60, before + 60, "#{dir}/html-minifier-config.json")
      qbash(command, stdout: fake_loog)
      assert_equal('{"collapseWhitespace":true}', File.read("#{output}/used-config.json"))
    end
  end

  def test_downloads_saxon_before_running_the_entries
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      stdout, = Open3.capture2('make', '-n', '-C', dir, 'entries', '-o', 'assets')
      assert_includes(stdout, 'Saxon-HE/13.1/Saxon-HE-13.1.jar', stdout)
      assert_includes(stdout, 'xmlresolver/6.1.1/xmlresolver-6.1.1.jar', stdout)
      assert_includes(stdout, 'xmlresolver/6.1.1/xmlresolver-6.1.1-data.jar', stdout)
    end
  end

  def test_checks_the_size_of_cached_and_downloaded_jars
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      jar = 'xmlresolver-6.1.1.jar'
      cache = File.join(dir, '.m2/repository/org/xmlresolver/xmlresolver/6.1.1', jar)
      fetch = File.join(dir, 'bin/wget')
      FileUtils.mkdir_p([File.dirname(cache), File.dirname(fetch)])
      FileUtils.touch(cache)
      File.write(fetch, <<~BASH)
        #!/usr/bin/env bash
        set -eu
        while [ "$1" != -O ]; do shift; done
        printf '%s' "$PAYLOAD" > "$2"
      BASH
      FileUtils.chmod(0o755, fetch)
      env = { 'HOME' => dir, 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}", 'PAYLOAD' => '' }
      target = File.join(dir, 'target', jar)
      args = ['make', '-C', dir, "target/#{jar}"]
      refute_predicate(Open3.capture2e(env, *args).last, :success?)
      refute_path_exists(target)
      env['PAYLOAD'] = 'download'
      out, status = Open3.capture2e(env, *args)
      assert_predicate(status, :success?, out)
      assert_equal('download', File.binread(target))
      File.unlink(target)
      File.binwrite(cache, 'cached')
      out, status = Open3.capture2e(env, *args)
      assert_predicate(status, :success?, out)
      assert_equal('cached', File.binread(target))
    end
  end

  def test_runs_stylelint_without_fixing_the_sources
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[bin sass].map { |path| File.join(dir, path) })
      File.write(File.join(dir, 'sass/main.scss'), '')
      File.write(File.join(dir, 'bin/stylelint'), "#!/usr/bin/env bash\necho \"$@\" > \"$(dirname \"$0\")/args\"\n")
      FileUtils.chmod(0o755, File.join(dir, 'bin/stylelint'))
      system(
        { 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" },
        'make', '-C', dir, 'stylelint', out: File::NULL, err: File::NULL
      )
      refute_includes(File.read(File.join(dir, 'bin/args')), '--fix', 'make lets stylelint rewrite the sources')
    end
  end

  def test_leaves_no_saxon_jar_behind_when_the_download_fails
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      File.write(
        File.join(dir, 'bin/wget'),
        "#!/usr/bin/env bash\nwhile [ $# -gt 0 ]; do [ \"$1\" = -O ] && : > \"$2\"; shift; done\nexit 4\n"
      )
      FileUtils.chmod(0o755, File.join(dir, 'bin/wget'))
      system(
        { 'HOME' => dir, 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" },
        'make', '-C', dir, 'target/saxon.jar', out: File::NULL, err: File::NULL
      )
      refute_path_exists(File.join(dir, 'target/saxon.jar'), 'a failed download left saxon.jar behind')
    end
  end

  def test_overlapping_make_invocations_do_not_lose_a_completed_renderer_download
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(File.join(dir, 'bin'))
      fetch = File.join(dir, 'bin/wget')
      File.write(fetch, <<~SH)
        #!/usr/bin/env bash
        set -eu
        while [ "$1" != -O ]; do shift; done
        printf '%s' "$RESULT" > "$2"
        if [ "$RESULT" != nested ]; then
          RESULT=nested make "$JAR"
          exit "$RESULT"
        fi
      SH
      FileUtils.chmod(0o755, fetch)
      jar = 'target/xmlresolver-6.1.1.jar'
      env = { 'HOME' => dir, 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}", 'JAR' => jar }
      %w[0 4].each do |result|
        out, status = Open3.capture2e(env.merge('RESULT' => result), 'make', '-C', dir, jar)
        assert_equal(result == '0', status.success?, out)
        assert_equal(result == '0' ? '0' : 'nested', File.read(File.join(dir, jar)))
        assert_equal([File.basename(jar)], Dir.children(File.join(dir, 'target')))
        File.unlink(File.join(dir, jar))
      end
    end
  end

  def test_rebuilds_the_docker_image_after_a_stylesheet_changes
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[xsl target].map { |path| File.join(dir, path) })
      %w[
        Dockerfile entry.sh xsl/vitals.xsl Gemfile Gemfile.lock html-minifier-config.json
        eslint.config.js .stylelintrc.json
      ].each do |file|
        File.write(File.join(dir, file), '')
        File.utime(Time.now - 100, Time.now - 100, File.join(dir, file))
      end
      File.utime(Time.now - 100, Time.now - 100, File.join(dir, 'Makefile'))
      File.utime(Time.now - 100, Time.now - 100, File.join(dir, 'xsl'))
      File.write(File.join(dir, 'target/docker-image.txt'), 'x')
      File.utime(Time.now - 50, Time.now - 50, File.join(dir, 'target/docker-image.txt'))
      assert(system('make', '-C', dir, '-q', 'target/docker-image.txt', out: File::NULL, err: File::NULL), 'unchanged')
      File.utime(Time.now, Time.now, File.join(dir, 'xsl/vitals.xsl'))
      refute(system('make', '-C', dir, '-q', 'target/docker-image.txt', out: File::NULL, err: File::NULL))
    end
  end

  def test_rebuilds_the_docker_image_after_a_ruby_helper_changes
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[makes target].map { |path| File.join(dir, path) })
      %w[
        Dockerfile entry.sh makes/write-summary.rb Gemfile Gemfile.lock html-minifier-config.json
        eslint.config.js .stylelintrc.json
      ].each do |file|
        File.write(File.join(dir, file), '')
        File.utime(Time.now - 100, Time.now - 100, File.join(dir, file))
      end
      File.utime(Time.now - 100, Time.now - 100, File.join(dir, 'Makefile'))
      File.utime(Time.now - 100, Time.now - 100, File.join(dir, 'makes'))
      File.write(File.join(dir, 'target/docker-image.txt'), 'x')
      File.utime(Time.now - 50, Time.now - 50, File.join(dir, 'target/docker-image.txt'))
      assert(system('make', '-C', dir, '-q', 'target/docker-image.txt', out: File::NULL, err: File::NULL), 'unchanged')
      File.utime(Time.now, Time.now, File.join(dir, 'makes/write-summary.rb'))
      refute(system('make', '-C', dir, '-q', 'target/docker-image.txt', out: File::NULL, err: File::NULL))
    end
  end

  def test_drops_a_removed_script_from_the_generated_javascript_bundle
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[bin js].map { |path| File.join(dir, path) })
      File.write(File.join(dir, 'eslint.config.js'), '')
      File.write(File.join(dir, 'js/keep.js'), "keep();\n")
      removed = File.join(dir, 'js/removed.js')
      File.write(removed, "removed();\n")
      File.write(File.join(dir, 'bin/eslint'), "#!/bin/sh\nexit 0\n")
      File.write(File.join(dir, 'bin/uglifyjs'), "#!/bin/sh\ncat \"$@\"\n")
      FileUtils.chmod(0o755, %w[eslint uglifyjs].map { |name| File.join(dir, 'bin', name) })
      cmd = [{ 'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}" }, 'make', '-C', dir, 'target/js/main.js']
      bundle = File.join(dir, 'target/js/main.js')
      assert(system(*cmd, out: File::NULL, err: File::NULL))
      assert_includes(File.read(bundle), 'removed();')
      File.unlink(removed)
      previous = Time.now - 10
      %w[Makefile js/keep.js eslint.config.js].each do |path|
        File.utime(previous - 10, previous - 10, File.join(dir, path))
      end
      File.utime(previous, previous, bundle)
      FileUtils.touch(File.join(dir, 'js'))
      assert(system(*cmd, out: File::NULL, err: File::NULL))
      assert_equal("keep();\n", File.read(bundle))
    end
  end

  def test_lints_the_scripts_again_after_the_eslint_configuration_changes
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[js target/js].map { |path| File.join(dir, path) })
      %w[Makefile js/main.js eslint.config.js].each do |file|
        File.write(File.join(dir, file), '') unless file == 'Makefile'
        File.utime(Time.now - 100, Time.now - 100, File.join(dir, file))
      end
      File.utime(Time.now - 100, Time.now - 100, File.join(dir, 'js'))
      File.write(File.join(dir, 'target/js/main.js'), 'x')
      File.utime(Time.now - 50, Time.now - 50, File.join(dir, 'target/js/main.js'))
      assert(system('make', '-C', dir, '-q', 'target/js/main.js', out: File::NULL, err: File::NULL), 'unchanged')
      File.utime(Time.now, Time.now, File.join(dir, 'eslint.config.js'))
      refute(system('make', '-C', dir, '-q', 'target/js/main.js', out: File::NULL, err: File::NULL))
    end
  end

  def test_rebuilds_the_docker_image_after_a_lint_configuration_changes
    files = %w[
      Makefile Dockerfile entry.sh Gemfile Gemfile.lock html-minifier-config.json
      eslint.config.js .stylelintrc.json
    ]
    %w[eslint.config.js .stylelintrc.json].each do |config|
      Dir.mktmpdir do |dir|
        FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
        FileUtils.mkdir_p(File.join(dir, 'target'))
        files.each do |file|
          File.write(File.join(dir, file), '') unless file == 'Makefile'
          File.utime(Time.now - 100, Time.now - 100, File.join(dir, file))
        end
        File.write(File.join(dir, 'target/docker-image.txt'), 'x')
        File.utime(Time.now - 50, Time.now - 50, File.join(dir, 'target/docker-image.txt'))
        fresh = -> { system('make', '-C', dir, '-q', 'target/docker-image.txt', out: File::NULL, err: File::NULL) }
        assert(fresh.call, "the image is stale before #{config} changes")
        File.utime(Time.now, Time.now, File.join(dir, config))
        refute(fresh.call, "the image is not rebuilt after #{config} changes")
      end
    end
  end
end
