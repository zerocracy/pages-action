# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'redcarpet'
require_relative '../test__helper'

class TestBadgeMarkdown < Minitest::Test
  def test_markdown_destinations_preserve_literal_parentheses_in_the_base_url
    markdown = Redcarpet::Markdown.new(Redcarpet::Render::HTML)
    %w[stage)two/%23build stage(one/release stage(balanced)/release normal/%29].each do |suffix|
      base = "https://reports.example.test/#{suffix}"
      xml = xslt(
        '<xsl:apply-imports/>', '<fb/>',
        'today' => '2024-07-04T00:00:00Z', 'css' => '', 'js' => '', 'name' => 'simple', 'logo' => '', 'url' => base,
        'version' => '1', 'latest-version' => '1', 'fbe' => '1', 'adless' => 'true', 'css-links' => '', 'js-links' => ''
      )
      badge = xml.at_css('.copy')['data-text']
      parsed = Nokogiri::HTML.fragment(markdown.render(badge))
      assert_equal("#{base}/simple-vitals.html", parsed.at_css('a')&.[]('href'), badge)
      assert_equal("#{base}/simple-badge.svg", parsed.at_css('img')&.[]('src'), badge)
      assert_equal("#{base}/simple-vitals.html", xml.at_css('link[rel="canonical"]')['href'], badge)
    end
  end
end
