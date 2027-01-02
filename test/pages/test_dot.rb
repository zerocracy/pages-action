# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/to_xml'
require 'nokogiri'
require_relative '../test__helper'

class TestDot < Minitest::Test
  def test_shows_measure_taken_exactly_at_today_in_last_cell
    assert_equal(%w[2 3], cells(dot_table, 'average_stars').last(2), 'the measure at today is missing')
  end

  def test_keeps_the_same_weekly_value_when_tied_facts_change_order
    first = '<f><_id>2</_id><what>dimensions-of-terrain</what><when>2024-09-24T12:00:00Z</when>' \
            '<average_stars>1</average_stars><total_repos>7</total_repos></f>'
    second = '<f><_id>10</_id><what>dimensions-of-terrain</what><when>2024-09-24T14:00:00+02:00</when>' \
             '<average_stars>4</average_stars></f>'
    older = '<f><_id>99</_id><what>dimensions-of-terrain</what><when>2024-09-23T12:00:00Z</when>' \
            '<average_stars>9</average_stars></f>'
    [first + second, second + first].each do |tied|
      xml = xslt(
        "<r><xsl:apply-templates select='/' mode='dot'/></r>",
        "<fb>#{tied}#{older}</fb>",
        'today' => '2024-09-26T04:04:04Z'
      )
      assert_equal('4', cells(xml, 'average_stars').last)
      assert_equal('7', cells(xml, 'total_repos').last)
    end
  end

  def test_gives_every_row_as_many_cells_as_the_header
    xml = dot_table
    heads = xml.xpath('//thead/tr/th').size
    xml.xpath('//tbody/tr').each do |tr|
      assert_equal(heads, tr.xpath('th|td').size, "the row #{tr.xpath('th').text} has a wrong number of cells")
    end
  end

  def test_labels_each_row_with_its_dimension_in_alphabetical_order
    names = dot_table.xpath('//tbody/tr/th[@scope="row"]').map { |th| th.text.strip }
    assert_equal(%w[average_stars total_repos], names, 'the rows are not in alphabetical order')
  end

  def test_skips_blank_measurements_and_keeps_a_measured_zero
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2024-09-23T12:00:00Z</when>' \
      '<total_repos>6</total_repos><open_issues>4</open_issues></f>' \
      '<f><what>dimensions-of-terrain</what><when>2024-09-25T12:00:00Z</when>' \
      '<total_repos> </total_repos><open_issues>0</open_issues><total_stars> </total_stars></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('6', cells(xml, 'total_repos').last)
    assert_equal('0', cells(xml, 'open_issues').last)
    assert_empty(cells(xml, 'total_stars'))
  end

  def test_keeps_measured_terrain_values_when_later_floats_are_not_finite
    fb = Factbase.new
    earlier = fb.insert
    earlier.what = 'dimensions-of-terrain'
    earlier.when = Time.utc(2024, 9, 23)
    earlier.average_stars = 2.5
    earlier.average_forks = 0.0
    later = fb.insert
    later.what = 'dimensions-of-terrain'
    later.when = Time.utc(2024, 9, 24)
    later.average_stars = Float::NAN
    later.average_stars = 30.0
    later.average_forks = Float::INFINITY
    later.average_size = -Float::INFINITY
    later.total_files = 12
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>", Factbase::ToXML.new(fb).xml,
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('2.5', cells(xml, 'average_stars').last)
    assert_equal('0.0', cells(xml, 'average_forks').last)
    assert_empty(cells(xml, 'average_size'))
    assert_equal('12', cells(xml, 'total_files').last)
  end

  def test_puts_older_measure_into_its_own_week
    assert_equal(['', '', '6', '7'], cells(dot_table, 'total_repos'), 'the measure of 2024-09-18 moved')
  end

  private

  def dot_table
    xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2024-09-18T10:00:00Z</when>' \
      '<total_repos>6</total_repos><average_stars>2</average_stars></f>' \
      '<f><what>dimensions-of-terrain</what><when>2024-09-26T04:04:04Z</when>' \
      '<total_repos>7</total_repos><average_stars>3</average_stars></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
  end

  def cells(xml, name)
    xml.xpath("//tbody/tr[th='#{name}']/td").map { |td| td.text.strip }
  end
end
