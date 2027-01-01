# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'nokogiri'
require_relative '../test__helper'

class TestWhen < Minitest::Test
  def test_reads_imported_calendar_dates_at_midnight
    xml = xslt(
      '<r><xsl:for-each select="/fb/f"><t><xsl:value-of select="z:when(when)"/></t></xsl:for-each></r>',
      <<~XML
        <fb>
          <f><when t="S">2024-02-29</when></f>
          <f><when t="S">2024-03-01+04:00</when></f>
          <f><when><v>2024-03-01T00:15:00Z</v><v>2024-03-01</v></when></f>
          <f><when><v>2024-03-01</v><v>2024-03-01T01:30:00+02:00</v></when></f>
        </fb>
      XML
    )
    assert_equal(
      %w[2024-02-29T00:00:00Z 2024-03-01T00:00:00+04:00 2024-03-01T00:00:00Z 2024-03-01T01:30:00+02:00],
      xml.xpath('/r/t').map(&:text)
    )
  end

  def test_prints_a_date_without_a_timezone
    xml = xslt(
      '<r><xsl:value-of select="z:day(xs:date(z:when(/fb/f/when)))"/></r>',
      '<fb><f><when>2026-07-20T00:00:00Z</when></f></fb>'
    )
    assert_equal('2026-07-20', xml.xpath('/r').text, xml)
  end

  def test_compares_imported_iso_offsets_with_the_native_utc_timestamp
    xml = xslt(
      '<r><xsl:for-each select="/fb/f"><d><xsl:value-of select="adjust-dateTime-to-timezone(' \
      "z:when(when), xs:dayTimeDuration('PT0S'))\"/></d></xsl:for-each></r>",
      '<fb>' \
      '<f><when><v>2024-06-03T00:00:00Z</v><v>2024-06-03T03:30:00+0530</v></when></f>' \
      '<f><when>2024-06-02T18:30:00-0330</when></f>' \
      '<f><when>2024-06-03T01:00:00+03</when></f>' \
      '<f><when>2024-06-02T22:00:00z</when></f>' \
      '</fb>'
    )
    assert_equal(['2024-06-02T22:00:00Z'] * 4, xml.xpath('/r/d').map(&:text))
  end

  def test_orders_imported_times_within_one_second
    xml = xslt(
      '<r><xsl:for-each select="/fb/f"><t><xsl:value-of select="z:when(when)"/></t></xsl:for-each></r>',
      <<~XML
        <fb>
          <f><when><v>2024-12-31T23:59:59.91Z</v><v>2025-01-01T00:59:59.09+0100</v></when></f>
          <f><when><v>2024-12-31T23:59:59.09Z</v><v>2025-01-01T00:59:59.91+0100</v></when></f>
        </fb>
      XML
    )
    assert_equal(%w[2025-01-01T00:59:59.09+01:00 2024-12-31T23:59:59.09Z], xml.xpath('/r/t').map(&:text))
  end

  def test_dates_the_assessment_without_a_timezone
    xml = xslt(
      "<xsl:apply-templates select='/' mode='assessment'/>",
      "<fb><f><what>latest-assessment</what><text>All good.</text>
      <when>2026-09-01T00:00:00Z</when><total>1</total></f></fb>"
    )
    pre = xml.xpath("//*[local-name()='pre']").text
    refute_includes(pre, '2026-09-01Z', pre)
    assert_includes(pre, '2026-09-01', pre)
  end

  def test_takes_the_earliest_of_two_values_given_in_reverse_order
    assert_equal(
      '2024-09-02',
      day_of('<v>2024-09-25T10:00:00Z</v><v>2024-09-02T10:00:00Z</v>'),
      'the latest of two values was taken'
    )
  end

  def test_takes_the_earliest_of_three_values_in_any_order
    assert_equal(
      '2024-08-30',
      day_of('<v>2024-09-25T10:00:00Z</v><v>2024-08-30T10:00:00Z</v><v>2024-09-02T10:00:00Z</v>'),
      'the earliest of three values was not taken'
    )
  end

  def test_compares_values_as_moments_not_as_text
    assert_equal(
      '2024-09-02',
      day_of('<v>2024-09-01T23:30:00Z</v><v>2024-09-02T01:00:00+03:00</v>'),
      'the values were compared as text'
    )
  end

  private

  def day_of(values)
    xslt(
      '<r><xsl:value-of select="z:day(xs:date(z:when(/fb/f/when)))"/></r>',
      "<fb><f><when>#{values}</when></f></fb>"
    ).xpath('/r').text
  end
end
