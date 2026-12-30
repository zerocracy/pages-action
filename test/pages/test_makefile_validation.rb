# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestMakefileValidation < Minitest::Test
  def test_does_not_skip_fixture_assertions_when_a_name_matches_another_vitals_page
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      %w[tests target/html target/output/sample].each { |path| FileUtils.mkdir_p(File.join(dir, path)) }
      File.write(File.join(dir, 'tests/sample.yml'), "- xpaths: /html\n")
      File.write(File.join(dir, 'tests/sample-vitals.yml'), "- xpaths: /html/body/missing\n")
      File.write(File.join(dir, 'target/output/sample/sample-vitals.html'), '<html/>')
      File.write(File.join(dir, 'local.mk'), "include Makefile\ntarget/output/sample: ; @:\n")
      path = 'target/html/sample-vitals.html'
      File.write(File.join(dir, path), 'previous')
      out, status = Open3.capture2e('make', '-f', 'local.mk', path, chdir: dir)
      refute_predicate(status, :success?, out)
      assert_includes(out, 'tests/sample-vitals.yml')
      assert_includes(out, 'tests/sample.yml')
      assert_equal('previous', File.read(File.join(dir, path)))
    end
  end

  def test_restores_deleted_badge_and_vitals_files_for_an_existing_fixture
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      %w[target/html target/output/sample tests].each { |path| FileUtils.mkdir_p(File.join(dir, path)) }
      html = '<html><head><title>Sample</title></head><body><p>ok</p></body></html>'
      { '.html' => html, '-vitals.html' => html, '-badge.svg' => '<svg/>' }.each do |suffix, data|
        File.write(File.join(dir, "target/output/sample/sample#{suffix}"), data)
        File.write(File.join(dir, "target/html/sample#{suffix}"), data)
      end
      File.write(File.join(dir, 'tests/sample.yml'), "- xpaths: /html/body/p\n")
      File.write(File.join(dir, 'local.mk'), "include Makefile\ntarget/output/sample: ; @:\n")
      FileUtils.touch(File.join(dir, 'target/html/sample.html'))
      %w[sample-vitals.html sample-badge.svg].each do |name|
        path = File.join(dir, 'target/html', name)
        FileUtils.rm(path)
        stdout, status = Open3.capture2e('make', '-f', 'local.mk', 'target/html/sample.html', chdir: dir)
        assert_predicate(status, :success?, stdout)
        assert_path_exists(path, "Make reported success with no #{name}")
        assert_equal(File.binread(File.join(dir, 'target/output/sample', name)), File.binread(path))
      end
    end
  end

  def test_reruns_changed_xpath_even_when_output_directory_timestamp_is_unchanged
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      FileUtils.mkdir_p(%w[target/fb target/css target/js tests sass js].map { |path| File.join(dir, path) })
      %w[
        target/fb/sample.fb target/css/main.css target/js/test.js target/saxon.jar
        sass/main.scss js/main.js tests/symbols.js
      ].each do |file|
        File.write(File.join(dir, file), '')
      end
      File.write("#{dir}/html-minifier-config.json", '{}')
      File.write("#{dir}/tests/sample.yml", "- xpaths: /html/body/p\n")
      File.write("#{dir}/judges-probe", "#!/usr/bin/env bash\ntouch \"${@: -1}\"\n")
      File.write(
        "#{dir}/entry.sh",
        <<~SH
          #!/usr/bin/env bash
          set -e
          mkdir -p "${INPUT_OUTPUT}"
          for name in sample sample-vitals; do
              echo '<!DOCTYPE html><html><head><title>Probe</title></head><body><p>ok</p></body></html>' > "${INPUT_OUTPUT}/${name}.html"
          done
          echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > "${INPUT_OUTPUT}/sample-badge.svg"
        SH
      )
      %w[entry.sh judges-probe].each { |file| FileUtils.chmod(0o755, File.join(dir, file)) }
      before = Time.now - 120
      Dir.glob("#{dir}/**/*").select { |file| File.file?(file) }.each do |file|
        File.utime(before, before, file)
      end
      command = [
        'make', '-C', dir, 'target/html/sample.html', 'XSLS=', 'JUDGES=./judges-probe',
        '-o', 'target/css/main.css', '-o', 'target/js/test.js', '-o', 'target/saxon.jar',
        '-o', 'stylelint', '-o', 'target/js/main.js'
      ]
      stdout, stderr, status = Open3.capture3(*command)
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      {
        'target/output/sample' => 20, 'target/html/sample.html' => 30,
        'target/html/sample-vitals.html' => 30, 'target/fb/sample.fb' => 10
      }.each do |file, offset|
        File.utime(before + offset, before + offset, File.join(dir, file))
      end
      ['/html/body/missing', 'count(/html/body/p) = 2'].each do |xpath|
        File.write("#{dir}/tests/sample.yml", "- xpaths: #{xpath}\n")
        File.utime(before + 60, before + 60, "#{dir}/tests/sample.yml")
        stdout, stderr, status = Open3.capture3(*command)
        refute_predicate(status, :success?, "Changed XPath was not checked: #{stdout}\n#{stderr}")
        assert_includes(stderr, xpath)
      end
    end
  end
end
