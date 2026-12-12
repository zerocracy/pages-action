# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../test__helper'

class TestAwardsWindow < Minitest::Test
  def test_trims_numeric_windows_and_uses_the_default_for_a_blank_window
    { " \n " => '28', ' 7 ' => '7' }.each do |configured, days|
      fb = '<fb><f><what>pmp</what><area>hr</area>' \
           "<days_of_running_balance>#{configured}</days_of_running_balance></f></fb>"
      today = { 'today' => '2024-09-26T00:00:00Z' }
      value = xslt('<r><xsl:value-of select="$days"/></r>', fb, today)
      assert_equal(days, value.at_xpath('/r').text)
      section = xslt("<r><xsl:apply-templates select='/' mode='awards'/></r>", fb, today)
      assert_includes(section.xpath('//p').text, "(#{days} days before today)")
    end
  end
end
