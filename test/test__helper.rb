# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

ENV['RACK_ENV'] = 'test'

require 'simplecov'
require 'simplecov-cobertura'
unless Coverage.running? || ARGV.include?('--no-cov')
  SimpleCov.formatter = SimpleCov::Formatter::MultiFormatter.new(
    [
      SimpleCov::Formatter::HTMLFormatter,
      SimpleCov::Formatter::CoberturaFormatter
    ]
  )
  SimpleCov.minimum_coverage(90)
  SimpleCov.minimum_coverage_by_file(90)
  SimpleCov.start do
    enable_coverage_for_eval
    add_filter 'vendor/'
    add_filter 'target/'
    add_filter 'test/'
    track_files '{judges,lib}/**/*.rb'
  end
end

require 'minitest/reporters'
Minitest::Reporters.use!([Minitest::Reporters::SpecReporter.new])
Minitest.load(:minitest_reporter)

require 'cgi/escape'
require 'judges/options'
require 'loog'
require 'minitest/autorun'
require 'nokogiri'
require 'qbash'
require 'shellwords'

class Minitest::Test
  def load_it(judge, fb, options = {}, loog = Loog::NULL)
    $fb = fb
    $global = {}
    $local = {}
    $judge = judge
    $options = Judges::Options.new({ 'repositories' => 'foo/foo' }.merge(options))
    $loog = loog
    $compiled ||= {}
    $compiled[judge] ||= compiled(File.expand_path("../judges/#{judge}/#{judge}.rb", __dir__))
    $compiled[judge].call
  end

  def compiled(file)
    source = File.read(file)
    magic = source[/\A#\s*frozen_string_literal:\s*(?:true|false)\s*\n/] || ''
    body = source.delete_prefix(magic)
    wrapped = "#{magic}lambda do\n#{body.chomp}\nend"
    Object.new.instance_eval(wrapped, file, 0)
  end

  def stub_github(url, body:, method: :get, status: 200, headers: { 'content-type': 'application/json' })
    stub_request(method, url).to_return(status:, body: body.to_json, headers:)
  end

  def fake_loog
    ENV['RACK_RUN'] ? Loog::NULL : Loog::VERBOSE
  end

  def xsl_document(template, import = File.join(__dir__, '../xsl/vitals.xsl'))
    path = import.gsub(/[ %?#]/) { |char| format('%%%02X', char.ord) }
    "
        <xsl:stylesheet xmlns:xsl='http://www.w3.org/1999/XSL/Transform'
          xmlns:xs='http://www.w3.org/2001/XMLSchema' xmlns:z='https://www.zerocracy.com'
          version='2.0' exclude-result-prefixes='xs z'>
          <xsl:import href='#{CGI.escapeHTML(path)}'/>
          <xsl:template match='/'>#{template}</xsl:template>
        </xsl:stylesheet>
        "
  end

  def xslt(template, xml, vars = {})
    Dir.mktmpdir do |dir|
      xsl = File.join(dir, 'foo.xsl')
      File.write(xsl, xsl_document(template))
      input = File.join(dir, 'input.xml')
      File.write(input, xml)
      output = File.join(dir, 'output.xml')
      qbash(
        [
          "java -cp #{Shellwords.escape(File.join(__dir__, '../target/*'))} net.sf.saxon.Transform",
          "-s:#{Shellwords.escape(input)}",
          "-xsl:#{Shellwords.escape(xsl)}",
          "-o:#{Shellwords.escape(output)}"
        ] + vars.map { |k, v| Shellwords.escape("#{k}=#{v}") },
        stdout: fake_loog
      )
      Nokogiri::XML.parse(File.read(output))
    end
  end
end
