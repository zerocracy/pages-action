# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require 'nokogiri'

page = Nokogiri::HTML(File.read(ARGV.fetch(0)))
description = page.at_css('meta[name="description"]')&.[]('content')
url = page.at_css('meta[property="og:url"]')&.[]('content')
parts = []
parts << "<p>#{CGI.escapeHTML(description)}</p>\n" unless description.nil? || description.empty?
parts << "<p><a href=\"#{CGI.escapeHTML(url)}\">View published report</a></p>\n" unless url.nil? || url.empty?
return if parts.empty?
File.open(ARGV.fetch(1), 'a') do |file|
  file.write("\n\n") if file.size.positive?
  file.write(parts.join)
end
