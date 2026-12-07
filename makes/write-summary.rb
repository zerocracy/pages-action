# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi'
require 'nokogiri'

description = nil
url = nil
head = Nokogiri::XML::SAX::Document.new
head.define_singleton_method(:start_element) do |name, attributes|
  throw(:head_read) if name == 'body'
  next unless name == 'meta'
  meta = attributes.to_h
  description ||= meta['content'] if meta['name'] == 'description'
  url ||= meta['content'] if meta['property'] == 'og:url'
end
catch(:head_read) { Nokogiri::HTML4::SAX::Parser.new(head).parse_file(ARGV.fetch(0), 'UTF-8') }
summary = "<p>#{CGI.escapeHTML(description)}</p>\n"
summary += "<p><a href=\"#{CGI.escapeHTML(url)}\">View published report</a></p>\n" unless url.nil? || url.empty?
File.open(ARGV.fetch(1), 'a') { |file| file.write(summary) }
