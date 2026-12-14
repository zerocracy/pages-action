# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require 'yaml'
require_relative '../test__helper'

class TestReleaseWorkflow < Minitest::Test
  def test_uses_the_published_release_even_when_a_newer_numeric_tag_exists
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, 'README.md'), "- uses: zerocracy/pages-action@0.6.1\n")
      git = ->(*args) { assert(system('git', *args, chdir: dir, out: File::NULL, err: File::NULL)) }
      git.call('init', '--quiet')
      git.call('config', 'user.email', 'release@example.org')
      git.call('config', 'user.name', 'Release fixture')
      git.call('add', 'README.md')
      git.call('commit', '--quiet', '-m', 'release example')
      git.call('tag', '9.9.9')
      git.call('remote', 'add', 'origin', '.')
      File.write(File.join(dir, 'gh'), <<~SH)
        #!/usr/bin/env bash
        set -eu
        test "$*" = "api --hostname github.com --method GET --include repos/zerocracy/pages-action/releases/latest --jq .tag_name // empty"
        echo "HTTP/2.0 $STATUS response"
        echo
        if [ "$STATUS" != 200 ]; then exit 1; fi
        echo "$PUBLISHED"
      SH
      File.chmod(0o755, File.join(dir, 'gh'))
      assert_equal('- uses: zerocracy/pages-action@1.2.3', update(dir, '1.2.3'))
      ['', '2.0.0-rc.1'].each { |tag| assert_equal('- uses: zerocracy/pages-action@1.2.3', update(dir, tag)) }
      assert_equal('- uses: zerocracy/pages-action@1.2.3', update(dir, '', '404'))
      assert_equal('- uses: zerocracy/pages-action@1.2.3', update(dir, '', '503'))
    end
  end

  def test_updates_only_the_version_of_the_documented_action
    flow = YAML.load_file(File.join(__dir__, '../../.github/workflows/up.yml'))
    edit = flow.fetch('jobs').fetch('up').fetch('steps').find { |step| step.key?('run') }.fetch('run')
    original = <<~README
      See `zerocracy/pages-action@0.5.0` for the previous setup.
      jobs:
        - uses: zerocracy/pages-action@0.9.1 # keep this note
        - uses: other/pages-action@2.5.0
        - uses: zerocracy/pages-action@master
    README
    Dir.mktmpdir do |dir|
      readme = File.join(dir, 'README.md')
      File.write(readme, original)
      run_step(edit, { 'LATEST' => '1.2.3' }, dir)
      assert_equal(original.sub('@0.9.1', '@1.2.3'), File.read(readme))
    end
  end

  def test_edits_the_pr_base_even_when_a_release_tag_already_contains_the_new_version
    flow = YAML.load_file(File.join(__dir__, '../../.github/workflows/up.yml'))
    steps = flow.fetch('jobs').fetch('up').fetch('steps')
    checkout = steps.find { |step| step['uses'].to_s.start_with?('actions/checkout@') }
    edit = steps.find { |step| step.key?('run') }.fetch('run')
    Dir.mktmpdir do |dir|
      git = ->(*args) { assert(system('git', *args, chdir: dir, out: File::NULL, err: File::NULL)) }
      git.call('init', '--quiet', '--initial-branch=master')
      git.call('config', 'user.email', 'release@example.org')
      git.call('config', 'user.name', 'Release fixture')
      readme = File.join(dir, 'README.md')
      File.write(readme, "Release notes\n- uses: zerocracy/pages-action@1.2.3\n")
      git.call('add', 'README.md')
      git.call('commit', '--quiet', '-m', 'release documentation')
      git.call('tag', '1.2.3')
      File.write(readme, "Master notes\n- uses: zerocracy/pages-action@1.1.9\n")
      git.call('commit', '--quiet', '-am', 'independent documentation update')
      git.call('remote', 'add', 'origin', '.')
      git.call('checkout', '--quiet', checkout.dig('with', 'ref') || 'refs/tags/1.2.3')
      run_step(edit, { 'LATEST' => '1.2.3' }, dir)
      diff, status = Open3.capture2('git', 'diff', '--', 'README.md', chdir: dir)
      assert_predicate(status, :success?)
      assert_includes(diff, '-- uses: zerocracy/pages-action@1.1.9')
      assert_includes(diff, '+- uses: zerocracy/pages-action@1.2.3')
      assert_equal("Master notes\n- uses: zerocracy/pages-action@1.2.3\n", File.read(readme))
      assert_equal(steps.last.fetch('with').fetch('base'), checkout.dig('with', 'ref'))
    end
  end

  private

  def update(dir, published, status = '200')
    flow = YAML.load_file(File.join(__dir__, '../../.github/workflows/up.yml'))
    jobs = flow.fetch('jobs')
    cmd = jobs.fetch('up').fetch('steps').find { |step| step.key?('run') }.fetch('run')
    env = { 'PATH' => "#{dir}:#{ENV.fetch('PATH')}", 'PUBLISHED' => published, 'STATUS' => status }
    env['RUNNER_TEMP'] = dir
    readme = File.join(dir, 'README.md')
    if jobs.key?('release')
      assert_equal({ 'contents' => 'read' }, flow.fetch('permissions'))
      assert_equal('release', jobs.fetch('up').fetch('needs'))
      assert_equal("needs.release.outputs.tag != ''", jobs.fetch('up').fetch('if'))
      out = File.join(dir, 'github-output')
      File.write(out, '')
      release = jobs.fetch('release').fetch('steps').first.fetch('run')
      run_step(release, env.merge('GITHUB_OUTPUT' => out), dir, success: status != '503')
      label = File.read(out).strip
      return File.read(readme).strip if label.empty?
      env['LATEST'] = label.delete_prefix('tag=')
    end
    run_step(cmd, env, dir)
    File.read(readme).strip
  end

  def run_step(command, env, dir, success: true)
    stdout, stderr, status = Open3.capture3(env, 'bash', '-eo', 'pipefail', '-c', command, chdir: dir)
    assert_equal(success, status.success?, "#{stdout}\n#{stderr}")
  end
end
