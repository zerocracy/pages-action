# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require_relative 'test__helper'

class TestEntryPagesUrl < Minitest::Test
  def test_uses_public_pages_only_on_github_dot_com_and_preserves_an_explicit_url
    script = File.read(File.join(__dir__, '../entry.sh'))[/^url=\$\{INPUT_URL\}\n.*?(?=^html=)/m]
    refute_nil(script)
    path = 'https://git.example.org/pages/acme/report'
    [
      ['https://github.com', 'acme', 'acme/report', '', 'https://acme.github.io/report'],
      ['https://github.com', nil, 'acme/report', '', ''],
      ['https://github.com', 'acme', nil, '', ''],
      ['https://github.com', nil, 'acme/report', path, path],
      ['https://git.example.org', 'acme', 'acme/report', '', ''],
      ['https://git.example.org', 'acme', 'acme/report', "#{path}/", path]
    ].each do |server, owner, repo, input, expected|
      env = {
        'GITHUB_SERVER_URL' => server, 'GITHUB_REPOSITORY' => repo,
        'GITHUB_REPOSITORY_OWNER' => owner, 'INPUT_URL' => input
      }
      stdout, stderr, status = Open3.capture3(env, 'bash', '-e', '-c', "#{script}\nprintf 'result=%s' \"$url\"")
      assert_predicate(status, :success?, stderr)
      assert_equal("result=#{expected}", stdout.lines.last)
    end
  end
end
