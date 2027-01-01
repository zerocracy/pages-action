# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require_relative '../test__helper'

class TestEvaSummary < Minitest::Test
  def test_computes_indexes_from_exact_earned_value_amounts
    unit = 10**400
    xml = xslt(
      '<r><xsl:apply-templates select="/fb/f"/></r>',
      <<~XML
        <fb>
          <f><what>earned-value</what><ac>#{2 * unit}</ac><ev>#{unit}</ev><pv>#{unit}</pv></f>
          <f><what>earned-value</what><ac>0</ac><ev>2</ev><pv>1</pv></f>
          <f><what>earned-value</what><ac>1</ac><ev>2</ev><pv>0</pv></f>
          <f><what>earned-value</what><ac>9007199254740993</ac><ev>3</ev><pv>4</pv></f>
        </fb>
      XML
    )
    texts = xml.xpath('/r/p').map { |node| node.text.strip }
    assert_equal("AC: #{2 * unit}, EV: #{unit}, PV: #{unit}, CPI: 0.50, SPI: 1.00.", texts.first, xml)
    assert_equal(['Not enough data in the latest earned-value fact.'] * 2, texts[1..2], xml)
    assert_includes(texts.last, 'AC: 9007199254740993,', xml)
  end

  def test_treats_an_overflowing_performance_index_as_unavailable
    metrics =
      [%w[1e-308 1e308 1e308], %w[1e308 1e308 1e-308]].map do |ac, ev, pv|
        "<f><what>earned-value</what><ac>#{ac}</ac><ev>#{ev}</ev><pv>#{pv}</pv></f>"
      end
    xml = xslt('<r><xsl:apply-templates select="/fb/f"/></r>', "<fb>#{metrics.join}</fb>")
    assert_equal(['Not enough data in the latest earned-value fact.'] * 2, xml.xpath('/r/p').map(&:text))
  end

  def test_template_long
    xml = xslt(
      '<xsl:apply-templates select="/fb/f"/>',
      '
      <fb>
        <f>
          <what>earned-value</what>
          <ac>444</ac>
          <ev>555</ev>
          <pv>666</pv>
        </f>
      </fb>
      '
    )
    refute(xml.xpath('/p/text()').to_s.start_with?('Not enough data'))
  end

  def test_template_short
    xml = xslt(
      '<xsl:apply-templates select="/fb/f"/>',
      '
      <fb>
        <f>
          <what>earned-value</what>
        </f>
      </fb>
      '
    )
    assert(xml.xpath('/p/text()').to_s.start_with?('Not enough data'))
  end

  def test_template_uses_one_value_from_multi_valued_properties
    xml = xslt(
      '<r><xsl:apply-templates select="/fb/f"/></r>',
      '
      <fb>
        <f>
          <what>earned-value</what>
          <ac><v>4</v><v>5</v></ac>
          <ev>3</ev>
          <pv>6</pv>
        </f>
      </fb>
      '
    )
    assert_equal('AC: 4, EV: 3, PV: 6, CPI: 0.75, SPI: 0.50.', xml.xpath('/r').text.strip, xml)
  end

  def test_rejects_nonfinite_values_in_each_amount_and_property_shape
    names = %w[ac ev pv]
    cases = %w[NaN INF -INF 1e309 -1e309].product(names, [false, true])
    facts = cases.map do |value, invalid, wrapped|
      amounts = names.map do |name|
        number = name == invalid ? value : '2'
        content = wrapped ? "<v>#{number}</v><v>2</v>" : number
        "<#{name}>#{content}</#{name}>"
      end.join
      "<f><what>earned-value</what>#{amounts}</f>"
    end.join
    xml = xslt('<r><xsl:apply-templates select="/fb/f"/></r>', "<fb>#{facts}</fb>")
    texts = xml.xpath('/r/p').map { |node| node.text.strip }
    assert_equal(cases.size, texts.size, xml)
    cases.zip(texts).each do |scenario, text|
      assert(text.start_with?('Not enough data'), "#{scenario.inspect}: #{text}")
    end
  end

  def test_keeps_zero_negative_and_large_finite_amounts
    facts = [[4, 0, 6], [4, -3, 6], %w[1e307 1e307 1e307]].map do |ac, ev, pv|
      "<f><what>earned-value</what><ac>#{ac}</ac><ev>#{ev}</ev><pv>#{pv}</pv></f>"
    end.join
    xml = xslt('<r><xsl:apply-templates select="/fb/f"/></r>', "<fb>#{facts}</fb>")
    texts = xml.xpath('/r/p').map { |node| node.text.strip }
    assert_equal('AC: 4, EV: 0, PV: 6, CPI: 0.00, SPI: 0.00.', texts[0], xml)
    assert_equal('AC: 4, EV: -3, PV: 6, CPI: -0.75, SPI: -0.50.', texts[1], xml)
    assert_includes(texts[2], 'CPI: 1.00, SPI: 1.00.', xml)
  end

  def test_shows_no_summary_when_ac_is_zero
    xml = xslt(
      '<r><xsl:apply-templates select="/fb/f"/></r>',
      '
      <fb>
        <f>
          <what>earned-value</what>
          <ac>0</ac>
          <ev>5</ev>
          <pv>7</pv>
        </f>
      </fb>
      '
    )
    assert_equal('Not enough data in the latest earned-value fact.', xml.xpath('/r').text.strip, xml)
  end

  def test_shows_no_summary_when_pv_is_zero
    xml = xslt(
      '<r><xsl:apply-templates select="/fb/f"/></r>',
      '
      <fb>
        <f>
          <what>earned-value</what>
          <ac>5</ac>
          <ev>5</ev>
          <pv>0</pv>
        </f>
      </fb>
      '
    )
    assert_equal('Not enough data in the latest earned-value fact.', xml.xpath('/r').text.strip, xml)
  end

  def test_picks_the_latest_fact
    xml = xslt(
      "<r><xsl:value-of select=\"z:latest(/fb/f[what='earned-value'])/ev\"/></r>",
      '
      <fb>
        <f>
          <_id>10</_id>
          <what>earned-value</what>
          <when>2024-07-04T10:00:00Z</when>
          <ev>90</ev>
        </f>
        <f>
          <_id>9</_id>
          <what>earned-value</what>
          <when>2024-06-01T10:00:00Z</when>
          <ev>10</ev>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_equal('90', xml.xpath('/r/text()').to_s, xml)
  end

  def test_keeps_the_same_identified_earned_value_observation_after_an_import_reorders_the_facts
    assert_eva_point([[2, '15T12:00:00Z', 50], [10, '15T14:00:00+02:00', 150], [99, '15T11:00:00Z', 80]], '7/15')
  end

  def test_counts_sunday_and_monday_representations_of_one_instant_as_one_observation
    assert_eva_point([[10, '14T23:30:00Z', 150], [2, '15T00:30:00+01:00', 50]], '7/14')
    assert_eva_point([[10, '14T23:30:00-01:00', 150], [2, '15T00:30:00Z', 50]], '7/15')
  end

  def test_summary_and_chart_pick_the_same_tied_observation
    facts =
      [50, 150].map do |ev|
        "<f><what>earned-value</what><when>2024-07-15T12:00:00Z</when><ac>100</ac><ev>#{ev}</ev><pv>100</pv>" \
          "<n_cpi>#{ev / 100.0}</n_cpi><n_spi>#{ev / 100.0}</n_spi></f>"
      end
    params = %w[css js name logo url version latest-version fbe adless css-links js-links].to_h { |key| [key, ''] }
    xml = xslt('<xsl:apply-imports/>', "<fb>#{facts.join}</fb>", params.merge('today' => '2024-07-18T00:00:00Z'))
    summary = xml.at_xpath('//h2[contains(., "Earned Value")]/following-sibling::p[1]')
    assert_equal('AC: 100, EV: 150, PV: 100, CPI: 1.50, SPI: 1.50.', summary.text)
    chart = xml.at_xpath('//script[contains(., "qo_render(") and contains(., "earned-value")]').text
    %w[CPI SPI].each { |label| assert_match(/label:'#{label}',[^}]*data:\[1\.5\]/, chart) }
  end

  private

  def assert_eva_point(observations, date)
    facts =
      observations.map do |id, time, ev|
        "<f><_id>#{id}</_id><what>earned-value</what><when>2024-07-#{time}</when><ac>100</ac><ev>#{ev}</ev>" \
          "<pv>100</pv><n_cpi>#{ev / 100.0}</n_cpi><n_spi>#{ev / 100.0}</n_spi></f>"
      end
    params = %w[css js name logo url version latest-version fbe adless css-links js-links].to_h { |key| [key, ''] }
    labels = %w[CPI SPI]
    [facts, facts.reverse].each do |order|
      xml = xslt('<xsl:apply-imports/>', "<fb>#{order.join}</fb>", params.merge('today' => '2024-07-18T00:00:00Z'))
      summary = xml.at_xpath('//h2[contains(., "Earned Value")]/following-sibling::p[1]')
      assert_equal('AC: 100, EV: 150, PV: 100, CPI: 1.50, SPI: 1.50.', summary.text)
      script = xml.at_xpath('//script[contains(., "qo_render(") and contains(., "earned-value")]').text
      assert_includes(script, "labels:['#{date}']")
      labels.each { |label| assert_match(/label:'#{label}',[^}]*data:\[1\.5\]/, script) }
    end
  end
end
