# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'nokogiri'
require_relative 'test__helper'

class TestXslt < Minitest::Test
  def test_paths_with_query_and_fragment_delimiters_remain_local_files
    path = '/tmp/build #1/copy?draft/100%20/vitals.xsl'
    doc = Nokogiri::XML(xsl_document('', path), &:strict)
    href = doc.at_xpath('//xsl:import', 'xsl' => 'http://www.w3.org/1999/XSL/Transform')['href']
    assert_equal('/tmp/build%20%231/copy%3Fdraft/100%2520/vitals.xsl', href)
  end

  def test_keeps_an_import_path_with_quotes_and_ampersands_valid
    path = "/tmp/pages'quote&amp"
    xml = Nokogiri::XML(xsl_document('', path), &:strict)
    assert_equal(
      path,
      xml.xpath('//xsl:import', 'xsl' => 'http://www.w3.org/1999/XSL/Transform').first['href'],
      'the import path did not round-trip'
    )
  end
end
