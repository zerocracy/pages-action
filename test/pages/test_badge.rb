# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'nokogiri'
require 'open3'
require 'shellwords'
require_relative '../test__helper'

class TestBadge < Minitest::Test
  def test_validate_svg
    f = File.join(__dir__, '../../target/html/simple-badge.svg')
    assert_path_exists(f, 'make did not put the badge next to the pages')
    svg = File.read(f)
    xml =
      begin
        Nokogiri::XML.parse(svg) do |c|
          c.norecover
          c.strict
        end
      rescue StandardError => e
        raise("#{svg}\n\n#{e}")
      end
    assert_empty(xml.errors, svg)
    refute_empty(xml.xpath("/*[local-name()='svg']"), svg)
  end

  def test_uses_timestamps_from_the_factbase_json_export
    xml = badge_svg(
      '<fb><f><award>12</award><when t="S">2023-12-29 01:20:30 UTC</when></f>' \
      '<f><award>99</award><when t="S">2024-01-02 01:20:30 UTC</when></f></fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+12.0')
  end

  def test_shows_plus_zero_when_average_is_exactly_zero
    xml = badge_svg('<fb/>')
    texts = xml.xpath("//*[local-name()='text']").map(&:text)
    refute_includes(texts, '-0', "Badge with a zero average must not show a negative sign:\n#{xml}")
    assert_includes(texts, '+0.0', xml)
  end

  def test_scales_the_entire_badge_when_its_viewport_is_resized
    [[0, 93], [55, 103], [-100, 109]].each do |score, width|
      xml = badge_svg(
        "<fb><f><award>#{score}</award><when>2023-12-01T00:00:00Z</when></f></fb>",
        "adless=#{score.negative?}"
      )
      svg = xml.root
      assert_equal([width.to_s, '20'], [svg['width'], svg['height']])
      assert_equal("0 0 #{width} 20", svg['viewBox'])
    end
  end

  def test_hides_logo_when_adless
    xml = badge_svg('<fb/>', 'adless=true')
    assert_empty(xml.xpath("//*[local-name()='g'][@transform]"), xml)
  end

  def test_centers_avg_label_when_adless
    xml = badge_svg('<fb/>', 'adless=true')
    labels = xml.xpath("//*[local-name()='text'][text()='avg']")
    refute_empty(labels, 'Badge must contain avg text elements')
    labels.each do |label|
      assert_equal('25', label['x'], "In adless mode, avg text must be centered at x=25:\n#{xml}")
    end
  end

  def test_offsets_avg_label_for_logo_when_not_adless
    xml = badge_svg('<fb/>', 'adless=false')
    labels = xml.xpath("//*[local-name()='text'][text()='avg']")
    refute_empty(labels, 'Badge must contain avg text elements')
    labels.each do |label|
      assert_equal('35', label['x'], "In normal mode with logo, avg text must be at x=35:\n#{xml}")
    end
  end

  def test_offsets_avg_label_by_default_without_adless_param
    xml = badge_svg('<fb/>')
    labels = xml.xpath("//*[local-name()='text'][text()='avg']")
    refute_empty(labels, 'Badge must contain avg text elements')
    labels.each do |label|
      assert_equal('35', label['x'], "By default with logo, avg text must be at x=35:\n#{xml}")
    end
  end

  def test_centers_avg_label_when_adless_with_awards
    xml = badge_svg('<fb><f><award>10</award><when>2023-12-01T00:00:00Z</when></f></fb>', 'adless=true')
    labels = xml.xpath("//*[local-name()='text'][text()='avg']")
    refute_empty(labels)
    labels.each do |label|
      assert_equal('25', label['x'], "In adless mode with awards, avg text must be centered at x=25:\n#{xml}")
    end
  end

  def test_shows_logo_when_not_adless
    xml = badge_svg('<fb/>', 'adless=false')
    refute_empty(xml.xpath("//*[local-name()='g'][@transform]"), xml)
  end

  def test_shows_one_decimal_for_a_whole_average
    xml = badge_svg(
      "
      <fb>
        <f><award>4</award><when>2023-12-01T00:00:00Z</when></f>
        <f><award>4</award><when>2023-12-02T00:00:00Z</when></f>
      </fb>
      "
    )
    texts = xml.xpath("//*[local-name()='text']").map(&:text)
    assert_includes(texts, '+4.0', xml)
  end

  def test_counts_only_awards_of_the_last_256_days
    xml = badge_svg(
      '<fb><f><award>24</award><when>2023-12-01T00:00:00Z</when></f>' \
      '<f><award>-80</award><when>2023-04-15T00:00:00Z</when></f></fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+24.0', xml)
  end

  def test_rounds_a_half_away_from_zero
    xml = badge_svg(
      "<fb>#{[12, 13, 12, 12].map { |a| "<f><award>#{a}</award><when>2023-12-01T00:00:00Z</when></f>" }.join}</fb>"
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+12.3', xml)
  end

  def test_shows_minus_for_a_negative_average
    xml = badge_svg('<fb><f><award>-5</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '-5.0', xml)
  end

  def test_caps_a_big_negative_average
    xml = badge_svg('<fb><f><award>-1500</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '-999.0', xml)
  end

  def test_shows_no_minus_for_an_average_rounded_to_zero
    awards = Array.new(96) { 8 } + Array.new(97) { -8 }
    xml = badge_svg(
      "<fb>#{awards.map { |a| "<f><award>#{a}</award><when>2023-12-01T00:00:00Z</when></f>" }.join}</fb>"
    )
    refute_includes(xml.xpath("//*[local-name()='text']").map(&:text), '-0.0', xml)
  end

  def test_counts_an_award_made_exactly_at_today
    xml = badge_svg('<fb><f><award>9</award><when>2024-01-01T00:00:00</when></f></fb>')
    texts = xml.xpath("//*[local-name()='text']").map(&:text)
    refute_includes(texts, '+0.0', xml)
    assert_includes(texts, '+9.0', xml)
  end

  def test_skips_an_award_made_after_today
    xml = badge_svg(
      '<fb><f><award>9</award><when>2024-01-01T00:00:01</when></f>' \
      '<f><award>3</award><when>2023-12-31T00:00:00Z</when></f></fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+3.0', xml)
  end

  def test_rounds_an_average_that_is_not_a_multiple_of_five_hundredths
    awards = [1, 0, 0, 0, 0, 0, 0]
    xml = badge_svg(
      "<fb>#{awards.map { |a| "<f><award>#{a}</award><when>2023-12-01T00:00:00Z</when></f>" }.join}</fb>"
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+0.1', xml)
  end

  def test_rounds_an_average_of_two_thirds
    awards = [1, 1, 0]
    xml = badge_svg(
      "<fb>#{awards.map { |a| "<f><award>#{a}</award><when>2023-12-01T00:00:00Z</when></f>" }.join}</fb>"
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+0.7', xml)
  end

  def test_excludes_non_award_facts_from_average
    xml = badge_svg(
      '<fb>' \
      '<f><what>pmp</what><when>2023-12-01T00:00:00Z</when></f>' \
      '<f><what>quality-of-service</what><when>2023-12-02T00:00:00Z</when></f>' \
      '<f><what>quantity-of-deliverables</what><when>2023-12-02T12:00:00Z</when></f>' \
      '<f><award>12</award><when>2023-12-03T00:00:00Z</when></f>' \
      '</fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+12.0', xml)
  end

  def test_excludes_various_non_award_facts_with_multiple_awards
    xml = badge_svg(
      '<fb>' \
      '<f><what>pmp</what><area>hr</area><when>2023-12-01T00:00:00Z</when></f>' \
      '<f><what>earned-value</what><ev>100</ev><when>2023-12-05T00:00:00Z</when></f>' \
      '<f><what>repo-details</what><repository>1</repository><when>2023-12-10T00:00:00Z</when></f>' \
      '<f><what>reconciliation</what><who>7</who><balance>50</balance><when>2023-12-15T00:00:00Z</when></f>' \
      '<f><what>dimensions-of-terrain</what><total_stars>10</total_stars><when>2023-12-20T00:00:00Z</when></f>' \
      '<f><award>10</award><when>2023-12-21T00:00:00Z</when></f>' \
      '<f><award>-4</award><when>2023-12-22T00:00:00Z</when></f>' \
      '</fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '+3.0', xml)
  end

  def test_shows_zero_when_only_non_award_facts_are_present
    xml = badge_svg(
      '<fb>' \
      '<f><what>pmp</what><when>2023-12-01T00:00:00Z</when></f>' \
      '<f><what>quality-of-service</what><when>2023-12-02T00:00:00Z</when></f>' \
      '<f><what>who-has-name</what><who>1</who><name>jeff</name><when>2023-12-03T00:00:00Z</when></f>' \
      '</fb>'
    )
    texts = xml.xpath("//*[local-name()='text']").map(&:text)
    assert_includes(texts, '+0.0', xml)
    refute_includes(texts, 'NaN', xml)
  end

  def test_reads_award_dates_without_parsing_the_history_of_unrelated_events
    events = '<f><what>issue-was-opened</what><when>2024-01-01T12:00:00Z</when></f>' * 64
    award = '<f><who>42</who><award>7</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>'
    Dir.mktmpdir do |dir|
      input = File.join(dir, 'events.xml')
      File.write(input, "<fb>#{events}#{award}</fb>")
      %w[badge vitals].each do |name|
        profile = File.join(dir, "#{name}.html")
        sheet = File.join(__dir__, "../../xsl/#{name}.xsl")
        output, error, status = Open3.capture3(
          'java', '-cp', File.join(__dir__, '../../target/*'), 'net.sf.saxon.Transform',
          "-s:#{input}", "-xsl:#{sheet}", "-TP:#{profile}", 'today=2024-06-02T00:00:00Z',
          'name=demo', 'version=0.7.0', 'latest-version=0.7.0', 'fbe=1', 'adless=true',
          'css=', 'js=', 'logo=', 'url=', 'css-links=', 'js-links='
        )
        assert_predicate(status, :success?, error)
        assert_includes(output, '+7.0', name)
        calls = Nokogiri::HTML(File.read(profile)).at_xpath('//td[.="xsl:function z:when"]/following-sibling::td[1]')
        assert_operator(calls.text.delete(',').to_i, :<, 64, name)
      end
    end
  end

  def test_excludes_non_award_facts_across_negative_and_boundary_awards
    xml = badge_svg(
      '<fb>' \
      '<f><what>pmp</what><when>2023-12-01T00:00:00Z</when></f>' \
      '<f><what>latest-assessment</what><text>ok</text><when>2023-12-10T00:00:00Z</when></f>' \
      '<f><award>-5</award><when>2023-12-20T00:00:00Z</when></f>' \
      '<f><award>-15</award><when>2024-01-01T00:00:00</when></f>' \
      '<f><award>100</award><when>2023-04-15T00:00:00Z</when></f>' \
      '</fb>'
    )
    assert_includes(xml.xpath("//*[local-name()='text']").map(&:text), '-10.0', xml)
  end

  def test_paints_a_high_average_green
    xml = badge_svg('<fb><f><award>20</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_equal('#4c1', badge_fill(xml), xml)
    assert_equal('93', badge_width(xml), xml)
  end

  def test_paints_a_low_positive_average_orange
    xml = badge_svg('<fb><f><award>10</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_equal('#fb8530', badge_fill(xml), xml)
    assert_equal('93', badge_width(xml), xml)
  end

  def test_widens_the_badge_for_an_average_above_ninety_nine
    xml = badge_svg('<fb><f><award>150</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_equal('109', badge_width(xml), xml)
    assert_equal('#4c1', badge_fill(xml), xml)
  end

  def test_widens_the_badge_for_an_average_above_fifty
    xml = badge_svg('<fb><f><award>60</award><when>2023-12-01T00:00:00Z</when></f></fb>')
    assert_equal('103', badge_width(xml), xml)
    assert_equal('#4c1', badge_fill(xml), xml)
  end

  private

  def badge_fill(xml)
    xml.xpath("//*[local-name()='path'][starts-with(@d, 'M50 0')]").first['fill']
  end

  def badge_width(xml)
    xml.xpath("/*[local-name()='svg']").first['width']
  end

  def badge_svg(xml, *params)
    Dir.mktmpdir do |dir|
      input = File.join(dir, 'input.xml')
      File.write(input, xml)
      output = File.join(dir, 'output.xml')
      qbash(
        [
          "java -cp #{Shellwords.escape(File.join(__dir__, '../../target/*'))} net.sf.saxon.Transform",
          "-s:#{Shellwords.escape(input)}",
          "-xsl:#{Shellwords.escape(File.join(__dir__, '../../xsl/badge.xsl'))}",
          "-o:#{Shellwords.escape(output)}",
          'today=2024-01-01T00:00:00',
          *params
        ],
        stdout: fake_loog
      )
      Nokogiri::XML.parse(File.read(output))
    end
  end
end
