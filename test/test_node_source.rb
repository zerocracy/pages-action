# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'socket'
require 'tmpdir'
require_relative 'test__helper'

class TestNodeSource < Minitest::Test
  def test_skips_the_interpreter_on_an_empty_download
    status, marker = download([200, ''])
    refute_predicate(status, :success?)
    assert_nil(marker)
  end

  def test_rejects_a_persistent_http_error_with_a_body
    status, marker = download([404, 'not found'])
    refute_predicate(status, :success?)
    assert_nil(marker)
  end

  def test_retries_a_transient_failure_before_invoking_the_interpreter
    status, marker = download([503, 'try later'], [200, 'setup'])
    assert_predicate(status, :success?)
    assert_equal('setup', marker)
  end

  private

  def download(*responses)
    TCPServer.open('127.0.0.1', 0) do |server|
      thread = Thread.new { respond(server, responses) }
      begin
        Dir.mktmpdir do |dir|
          env = { 'NO_PROXY' => '127.0.0.1', 'no_proxy' => '127.0.0.1', 'CURL_HOME' => dir }
          _, status = Open3.capture2e(env, 'sh', '-c', command(server.addr[1]), chdir: dir)
          marker = File.join(dir, 'marker')
          return [status, File.exist?(marker) ? File.read(marker) : nil]
        end
      ensure
        thread.kill.join
      end
    end
  end

  def respond(server, responses)
    loop do
      socket = server.accept
      begin
        socket.gets("\r\n\r\n")
        code, body = responses.first
        responses.shift if responses.size > 1
        socket.write("HTTP/1.1 #{code} Test\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
      ensure
        socket.close
      end
    end
  end

  def command(port)
    docker = File.read(File.join(__dir__, '../Dockerfile')).gsub("\\\n", ' ')
    chain = docker[%r{curl [^\n]*?https://deb\.nodesource\.com/setup_\d+\.x.*?bash /tmp/nodesource_setup\.sh}]
    refute_nil(chain)
    chain.sub(%r{https://deb\.nodesource\.com/setup_\d+\.x}, "http://127.0.0.1:#{port}/")
         .sub('bash /tmp/nodesource_setup.sh', 'cp /tmp/nodesource_setup.sh marker')
         .gsub('/tmp/nodesource_setup.sh', 'setup.sh')
  end
end
