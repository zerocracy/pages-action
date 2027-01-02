# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntrySize < Minitest::Test
  def test_reports_an_update_only_from_a_complete_release_response
    with_workspace do |source, dir, input|
      curl = File.join(dir, 'bin/curl')
      File.write(curl, <<~SH)
        #!/usr/bin/env bash
        echo "$RELEASE_RESPONSE"
        exit "$RELEASE_STATUS"
      SH
      FileUtils.chmod(0o755, curl)
      output = File.join(dir, 'output/input facts-vitals.html')
      env = { 'LATEST_VERSION' => '', 'INPUT_ADLESS' => 'false', 'PAGES_ACTION_VERSION' => '1.0.0' }
      [
        ['{"tag_name":"9.8.7",', '18', false],
        ['{"tag_name":"9.8.7"}', '28', false],
        ['{"tag_name":"9.8.7",', '0', false],
        ['{"tag_name" : "9.8.7"}', '0', true]
      ].each do |response, code, expected|
        args = env.merge('RELEASE_RESPONSE' => response, 'RELEASE_STATUS' => code)
        out, err, status = run_entry(source, dir, input, args)
        assert_predicate(status, :success?, "#{out}\n#{err}")
        assert_equal(expected, File.read(output).include?('/releases/tag/9.8.7'), response)
      end
    end
  end

  def test_requests_the_latest_release_only_when_the_report_can_use_an_update_banner
    with_workspace do |source, dir, input|
      curl = File.join(dir, 'bin/curl')
      trace = File.join(dir, 'release-request')
      File.write(curl, <<~SH)
        #!/usr/bin/env bash
        echo "$*" >> "$RELEASE_TRACE"
        echo '{"tag_name":"9.8.7"}'
      SH
      FileUtils.chmod(0o755, curl)
      output = File.join(dir, 'output/input facts-vitals.html')
      env = { 'LATEST_VERSION' => '', 'RELEASE_TRACE' => trace }
      out, err, status = run_entry(source, dir, input, env)
      assert_predicate(status, :success?, "#{out}\n#{err}")
      refute_includes(File.read(output), '/releases/tag/9.8.7')
      refute_path_exists(trace)
      out, err, status = run_entry(source, dir, input, env.merge('INPUT_ADLESS' => 'false'))
      assert_predicate(status, :success?, "#{out}\n#{err}")
      assert_equal(1, File.readlines(trace).size)
      assert_includes(File.read(trace), 'https://api.github.com/repos/zerocracy/pages-action/releases/latest')
      assert_includes(File.read(output), '/releases/tag/9.8.7')
    end
  end

  def test_keeps_the_published_set_if_a_successful_export_is_missing_or_empty
    %w[missing empty].each do |mode|
      with_workspace do |source, dir, input|
        output = File.join(dir, 'output')
        FileUtils.mkdir_p(output)
        json = File.join(output, 'input facts.json')
        page = File.join(output, 'input facts-vitals.html')
        File.write(json, 'previous JSON')
        File.write(page, 'previous page')
        stdout, stderr, status = run_entry(source, dir, input, { 'JSON_EXPORT' => mode })
        refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
        assert_includes(stderr, 'input facts.json')
        assert_equal('previous JSON', File.read(json))
        assert_equal('previous page', File.read(page))
        assert_equal([File.basename(page), File.basename(json)], Dir.children(output).sort)
      end
    end
  end

  def test_passes_the_binary_size_after_the_judges_update_to_the_renderer
    with_workspace do |source, dir, input|
      stdout, stderr, status = run_entry(source, dir, input)
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      html = File.read(File.join(dir, 'output/input facts-vitals.html'))
      assert_includes(html, 'Fbe: 0.0.50.')
      assert_includes(html, "title=\"#{File.size(input)} bytes\"")
      assert_includes(html, '20kB</span>')
    end
  end

  def test_unavailable_fbe_version
    with_workspace do |source, dir, input|
      File.write(File.join(dir, 'bin/bundle'), <<~SH)
        #!/bin/sh
        if [ "$*" = 'info fbe' ]; then
          printf '  * fbe (invalid)\\n'
          exit 7
        fi
      SH
      summary = File.join(dir, 'summary.md')
      stdout, stderr, status = run_entry(source, dir, input, 'GITHUB_STEP_SUMMARY' => summary)
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      html = File.read(File.join(dir, 'output/input facts-vitals.html'))
      assert_includes(html, 'Fbe: unavailable.')
    end
  end

  def test_keeps_the_published_report_if_a_required_inline_asset_cannot_be_read
    %w[target/css/main.css target/js/main.js].each do |asset|
      with_workspace do |source, dir, input|
        File.unlink(File.join(dir, asset))
        FileUtils.mkdir_p(File.join(dir, 'output'))
        published = File.join(dir, 'output/input facts-vitals.html')
        File.write(published, 'previous report')
        stdout, stderr, status = run_entry(source, dir, input)
        refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
        assert_includes(stderr, asset)
        assert_equal('previous report', File.read(published))
      end
    end
  end

  def test_keeps_published_files_when_a_destination_is_a_directory
    with_workspace do |source, dir, input|
      badge = File.join(dir, 'output/input facts-badge.svg')
      FileUtils.mkdir_p(File.join(dir, 'output/input facts.xml'))
      File.write(badge, 'old badge')
      stdout, stderr, status = run_entry(source, dir, input)
      refute_predicate(status, :success?, "#{stdout}\n#{stderr}")
      assert_equal('old badge', File.read(badge))
      refute_path_exists(File.join(dir, 'output/input facts-vitals.html'))
    end
  end

  def test_reports_its_own_figures_when_another_run_publishes_to_the_same_path
    with_workspace do |source, dir, input|
      File.write(File.join(dir, 'bin/ruby'), <<~SH)
        #!/usr/bin/env bash
        set -eu
        "$ACTUAL_RUBY" "$@"
        if [[ "$1" == */makes/publish.rb ]]; then
          mkdir second
          cp "$3"/* second/
          echo '<meta name="description" content="Later report">' > "second/$4-vitals.html"
          "$ACTUAL_RUBY" "$1" second "$3" "$4"
        fi
      SH
      FileUtils.chmod(0o755, File.join(dir, 'bin/ruby'))
      File.write(File.join(dir, 'bin/bundle'), <<~SH)
        #!/usr/bin/env bash
        if [ "$1" = exec ]; then
          export BUNDLE_GEMFILE="$ACTUAL_GEMFILE"
          shift
          exec "$@"
        fi
        echo '  * fbe (0.0.50)'
      SH
      summary = File.join(dir, 'summary.md')
      File.write(summary, "Earlier steps\n")
      env = {
        'ACTUAL_RUBY' => RbConfig.ruby, 'ACTUAL_GEMFILE' => File.join(source, 'Gemfile'),
        'GITHUB_STEP_SUMMARY' => summary
      }
      out, err, status = run_entry(source, dir, input, env)
      assert_predicate(status, :success?, "#{out}\n#{err}")
      assert_includes(File.read(File.join(dir, 'output/input facts-vitals.html')), 'Later report')
      text = File.read(summary)
      assert_includes(text, "Earlier steps\n")
      assert_includes(text, '0 total points earned')
      refute_includes(text, 'Later report')
      refute_path_exists(File.join(dir, 'output/.summary'))
    end
  end

  private

  def with_workspace
    source = File.expand_path('..', __dir__)
    saxon = File.join(source, 'target/saxon.jar')
    skip("Saxon not built at #{saxon}") unless File.exist?(saxon)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(%w[bin target/css target/js].map { |path| File.join(dir, path) })
      FileUtils.ln_s(File.join(source, 'makes'), File.join(dir, 'makes'))
      FileUtils.ln_s(File.join(source, 'xsl'), File.join(dir, 'target/xsl'))
      Dir.glob(File.join(source, 'target/*.jar')).each do |jar|
        FileUtils.ln_s(jar, File.join(dir, 'target', File.basename(jar)))
      end
      File.write(File.join(dir, 'target/css/main.css'), 'body{}')
      File.write(File.join(dir, 'target/js/main.js'), '')
      input = File.join(dir, 'input facts.fb')
      File.write(input, 'я' * 10_000)
      File.write(
        File.join(dir, 'bin/judges'),
        <<~SH
          #!/usr/bin/env bash
          set -eu
          if [[ "$1" == print && "${@: -1}" == *.json ]]; then
            case "${JSON_EXPORT:-}" in
              missing) exit 0 ;;
              empty) : > "${@: -1}"; exit 0 ;;
            esac
          fi
          case "$1" in
            update) printf 'updated' >> "${@: -1}" ;;
            print) printf '<fb size="1"><f><note>hello</note></f></fb>' > "${@: -1}" ;;
          esac
        SH
      )
      File.write(File.join(dir, 'bin/bundle'), "#!/usr/bin/env bash\nprintf '  * fbe (0.0.50)\\n'\n")
      File.write(File.join(dir, 'bin/html-minifier'), "#!/usr/bin/env bash\nexit 0\n")
      %w[judges bundle html-minifier].each { |file| FileUtils.chmod(0o755, File.join(dir, 'bin', file)) }
      yield(source, dir, input)
    end
  end

  def run_entry(source, dir, input, env = {})
    Open3.capture3(
      {
        'PATH' => "#{dir}/bin:#{ENV.fetch('PATH')}",
        'JUDGES' => File.join(dir, 'bin/judges'),
        'GITHUB_WORKSPACE' => dir,
        'INPUT_FACTBASE' => input,
        'INPUT_OUTPUT' => 'output',
        'INPUT_URL' => 'https://example.com',
        'INPUT_ADLESS' => 'true',
        'INPUT_VERBOSE' => 'false',
        'INPUT_TODAY' => '2026-11-01T12:00:00Z',
        'LATEST_VERSION' => '0.0.1'
      }.merge(env),
      'bash', File.join(source, 'entry.sh'), dir
    )
  end
end
