# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require_relative 'test__helper'

class TestWriteSummary < Minitest::Test
  def test_appends_the_page_figures_and_publication_link
    text = summary_for('<meta property="og:url" content="https://example.org/report-vitals.html">')
    assert_includes(text, 'Existing summary')
    assert_includes(text, 'The &quot;project&quot; product: +4.3 average points per task, 13 total points earned.')
    assert_includes(text, '<a href="https://example.org/report-vitals.html">View published report</a>')
  end

  def test_omits_the_publication_link_for_a_local_report
    text = summary_for('')
    assert_includes(text, '13 total points earned.')
    refute_includes(text, '<a ')
  end

  def test_appends_the_report_after_a_markdown_block_without_a_final_newline
    previous = "~~~text\nBuild output\n~~~"
    text = summary_for('', previous)
    assert_match(/~~~\n+<p>The /, text)
  end

  def test_handles_missing_or_empty_meta_description_gracefully
    [
      '<meta property="og:url" content="https://example.org/report-vitals.html">',
      '<meta name="description"><meta property="og:url" content="https://example.org/report-vitals.html">',
      '<meta name="description" content=""><meta property="og:url" content="https://example.org/report-vitals.html">'
    ].each do |html|
      text = raw_summary_for(html)
      assert_equal(
        "Existing summary\n\n\n<p><a href=\"https://example.org/report-vitals.html\">View published report</a></p>\n",
        text
      )
    end
  end

  def test_leaves_summary_unchanged_when_description_and_url_are_absent
    text = raw_summary_for('<title>Empty report</title>')
    assert_equal("Existing summary\n", text)
  end

  def test_escapes_html_in_description_and_ignores_empty_url
    html = '<meta name="description" content="Sum &lt;10&gt; &amp; ok"><meta property="og:url" content="">'
    text = raw_summary_for(html)
    assert_equal("Existing summary\n\n\n<p>Sum &lt;10&gt; &amp; ok</p>\n", text)
  end

  def test_body_cannot_add_a_publication_link_to_a_local_report
    page = <<~HTML
      <html>
        <head><meta name="description" content="Local report"></head>
        <body><meta property="og:url" content="https://example.com/embedded"></body>
      </html>
    HTML
    assert_equal("<p>Local report</p>\n", raw_summary_for(page, ''))
  end

  def test_body_cannot_supply_a_missing_description
    page = <<~HTML
      <html>
        <head><meta property="og:url" content="https://example.com/vitals"></head>
        <body><section><meta name="description" content="Section note"></section></body>
      </html>
    HTML
    assert_equal(
      "<p><a href=\"https://example.com/vitals\">View published report</a></p>\n",
      raw_summary_for(page, '')
    )
  end

  def test_body_only_metadata_leaves_the_previous_step_intact
    page = <<~HTML
      <html>
        <head><title>Report</title></head>
        <body>
          <meta name="description" content="Embedded content">
          <meta property="og:url" content="https://example.com/embedded">
        </body>
      </html>
    HTML
    previous = "## Build\nFinished"
    assert_equal(previous, raw_summary_for(page, previous))
  end

  def test_escapes_html_in_publication_url_without_description
    html = '<meta property="og:url" content="https://example.org/r?a=1&amp;b=2">'
    text = raw_summary_for(html)
    assert_equal(
      "Existing summary\n\n\n<p><a href=\"https://example.org/r?a=1&amp;b=2\">View published report</a></p>\n",
      text
    )
  end

  private

  def summary_for(link, previous = "Existing summary\n")
    raw_summary_for(
      '<meta name="description" content="The &quot;project&quot; product: ' \
      "+4.3 average points per task, 13 total points earned.\">#{link}", previous
    )
  end

  def raw_summary_for(html, previous = "Existing summary\n")
    Dir.mktmpdir do |dir|
      input = File.join(dir, 'report.html')
      output = File.join(dir, 'summary.md')
      File.write(input, html)
      File.write(output, previous)
      stdout, stderr, status = Open3.capture3(
        RbConfig.ruby, File.expand_path('../makes/write-summary.rb', __dir__), input, output
      )
      assert_predicate(status, :success?, "#{stdout}\n#{stderr}")
      File.read(output)
    end
  end
end
