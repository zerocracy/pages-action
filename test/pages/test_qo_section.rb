# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'English'
require 'factbase'
require 'factbase/to_xml'
require_relative '../test__helper'

class TestQoSection < Minitest::Test
  def test_follows_one_mean_when_the_observations_switch_representation
    fb = Factbase.new
    [[20, [10, 30]], [nil, [30, 50]], [60, []]].each_with_index do |(average, samples), week|
      fact = fb.insert
      fact._id = week + 1
      fact.what = 'quality-of-service'
      fact.when = Time.utc(2024, 7, 1 + (7 * week))
      fact.average_issue_lifetime = average if average
      fact.n_average_issue_lifetime = 0.25 unless average
      samples.each { |sample| fact.some_issue_lifetime = sample }
    end
    load_it('normalize-metrics', fb)
    second = fb.query('(eq _id 2)').each.first
    assert_equal([1.0], second['n_some_issue_lifetime'])
    assert_nil(second['n_average_issue_lifetime'])
    assert_equal({ 'Average Issue Lifetime' => '0,1,2' }, service_series(Factbase::ToXML.new(fb).xml))
  end

  def test_keeps_the_latest_weekly_mean_and_preserves_imported_ratios_without_source_values
    series = service_series(<<~XML)
      <fb><f><what>quality-of-service</what><when>2024-07-01T12:00:00Z</when>
        <average_issue_lifetime>20</average_issue_lifetime><n_average_issue_lifetime>0</n_average_issue_lifetime>
        <n_average_review_time>0.2</n_average_review_time></f>
      <f><what>quality-of-service</what><when>2024-07-03T12:00:00Z</when>
        <some_issue_lifetime>40</some_issue_lifetime><n_some_issue_lifetime>1</n_some_issue_lifetime>
        <n_some_review_time>0.8</n_some_review_time></f></fb>
    XML
    expected = { 'Average Issue Lifetime' => '1', 'Average Review Time' => '0.2', 'Some Review Time' => '0.8' }
    assert_equal(expected, series)
  end

  def test_preserves_independent_baselines_in_previously_exported_xml
    xml = File.read(File.join(__dir__, 'fixtures/qos-independent-baselines.xml'))
    expected = { 'Average Issue Lifetime' => '0,null,2', 'Some Issue Lifetime' => 'null,0,null' }
    assert_equal(expected, service_series(xml))
  end

  def test_checks_a_shared_baseline_outside_the_visible_window
    series = service_series(<<~XML)
      <fb><f><what>quality-of-service</what><when>2023-07-01T12:00:00Z</when>
        <average_review_time>10</average_review_time><n_average_review_time>0</n_average_review_time></f>
      <f><what>quality-of-service</what><when>2024-07-01T12:00:00Z</when>
        <some_review_time t="F">1e-16</some_review_time><n_some_review_time>-1</n_some_review_time></f>
      <f><what>quality-of-service</what><when>2024-07-08T12:00:00Z</when>
        <average_review_time>0</average_review_time><n_average_review_time>-1</n_average_review_time></f></fb>
    XML
    assert_equal({ 'Average Review Time' => '-1,-1' }, series)
  end

  def test_exposes_the_selected_chart_series_by_plotted_week
    xml = xslt(
      <<~XSL,
        <r><xsl:call-template name="qo-section">
          <xsl:with-param name="what" select="'quality-of-service'"/>
          <xsl:with-param name="title" select="'QoS'"/>
        </xsl:call-template></r>
      XSL
      <<~XML,
        <fb>
          <f><when>2024-07-01T12:00:00Z</when><what>quality-of-service</what><n_composite>0</n_composite></f>
          <f><when>2024-07-05T12:00:00Z</when><what>quality-of-service</what><n_issue_lifetime>2</n_issue_lifetime></f>
          <f><when>2024-07-08T12:00:00Z</when><what>quality-of-service</what><n_issue_lifetime>3</n_issue_lifetime></f>
        </fb>
      XML
      'today' => '2024-07-09T00:00:00Z'
    )
    table = xml.at_xpath('//details[@id="quality-of-service-lines"]/table')
    refute_nil(table, xml)
    assert_equal('Chart values', table.at_xpath('caption').text)
    assert_equal(['Week', 'Relative change'], table.xpath('thead/tr/th[@scope="col"]').map(&:text))
    refute_nil(table.at_xpath('tbody'), xml)
    data = xml.at_xpath('//script').text
    assert_includes(data, "fullDates:['5 JUL 2024','8 JUL 2024']")
    assert_includes(data, 'data:[0,null]')
    assert_includes(data, 'data:[2,3]')
  end

  def test_identifies_relative_changes_only_in_normalized_charts
    facts = [%w[quality-of-service n_composite], %w[quantity-of-deliverables n_total_issues], %w[earned-value n_cpi]]
    input =
      facts.map do |name, metric|
        "<f><when>2024-07-15T12:00:00Z</when><what>#{name}</what><#{metric}>0.5</#{metric}></f>"
      end
    xml = xslt(<<~XSL, "<fb>#{input.join}</fb>", 'today' => '2024-07-16T00:00:00Z')
      <r><xsl:for-each select="/fb/f"><section><xsl:call-template name="qo-section">
        <xsl:with-param name="what" select="string(what)"/>
        <xsl:with-param name="title" select="string(what)"/>
      </xsl:call-template></section></xsl:for-each></r>
    XSL
    qos, qod, eva = xml.xpath('/r/section')
    [qos, qod].each do |section|
      assert_includes(section.xpath('p').text, 'first measurement')
      assert_equal('Relative change', section.at_xpath('.//thead/tr/th[2]').text)
    end
    refute_includes(eva.xpath('p').text, 'first measurement')
    assert_equal('Value', eva.at_xpath('.//thead/tr/th[2]').text)
  end

  def test_places_the_line_picker_beside_its_chart
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/></xsl:call-template></r>",
      '<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what><n_build_mttr>2</n_build_mttr></f></fb>',
      'today' => '2024-07-04T00:00:00Z'
    )
    id = xml.at_xpath('//canvas')['id']
    picker = xml.at_xpath("//details[@id='#{id}-lines']")
    refute_nil(picker, xml)
    assert_equal('Choose chart lines', picker.at_xpath('summary').text)
    refute_nil(picker.at_xpath('label/select'), xml)
    refute_nil(picker.at_xpath("label/input[@type='checkbox']"), xml)
  end

  def test_metric_colors_do_not_depend_on_fact_order
    facts = [
      '<f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>' \
      '<n_alpha>0.1</n_alpha><n_beta>0.2</n_beta><n_composite>0.5</n_composite></f>',
      '<f><when>2024-06-23T22:22:22Z</when><what>quality-of-service</what>' \
      '<n_beta>0.3</n_beta><n_alpha>0.4</n_alpha><n_composite>0.8</n_composite></f>'
    ]
    colors =
      [facts, facts.reverse].map do |order|
        xml = xslt(
          "<r><xsl:call-template name='qo-section'>" \
          "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
          "<xsl:with-param name='title' select=\"'QoS'\"/>" \
          '</xsl:call-template></r>',
          "<fb>#{order.join}</fb>",
          'today' => '2024-09-26T04:04:04Z'
        )
        script = xml.xpath('//script').map(&:content).join
        script.scan(/label:'([^']+)',borderColor:([^,]+)/).to_h
      end
    assert_equal(%w[Alpha Beta Composite], colors.first.keys.sort)
    assert_equal("'orange'", colors.first['Composite'])
    assert_equal(colors.first, colors.last, 'Import order must not change metric colors')
  end

  def test_gives_every_metric_its_own_color
    metrics = (1..15).map { |i| "<n_metric_#{(96 + i).chr}>0.#{i}</n_metric_#{(96 + i).chr}>" }.join
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      "<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>#{metrics}</f></fb>",
      'today' => '2024-09-26T04:04:04Z'
    )
    hues = xml.xpath('//script').map(&:content).join.scan(/borderColor:chroma\.hsl\((\d+),/).flatten
    assert_equal(15, hues.uniq.size, xml)
  end

  def test_resolves_simultaneous_weekly_measurements_by_numeric_fact_id
    facts =
      [
        ['2', '2024-07-03T10:00:00Z', '<n_composite>0.5</n_composite><n_latency>0.3</n_latency>'],
        ['10', '2024-07-03T12:00:00+02:00', '<n_composite>1.5</n_composite>'],
        ['20', '2024-07-02T10:00:00Z', '<n_composite>0.7</n_composite>'],
        ['21', '2024-07-04T10:00:00Z', '<n_composite>NaN</n_composite>']
      ].map do |id, time, fields|
        "<f><_id>#{id}</_id><when>#{time}</when><what>quality-of-service</what>#{fields}</f>"
      end
    [facts, facts.reverse].each do |order|
      xml = xslt(<<~XSL, "<fb>#{order.join}</fb>", 'today' => '2024-07-05T00:00:00Z')
        <r><xsl:call-template name="qo-section">
          <xsl:with-param name="what" select="'quality-of-service'"/>
          <xsl:with-param name="title" select="'QoS'"/>
        </xsl:call-template></r>
      XSL
      script = xml.at_xpath('//script').text
      assert_match(/label:'Composite',[^}]*data:\[1\.5\]/, script)
      assert_match(/label:'Latency',[^}]*data:\[0\.3\]/, script)
    end
  end

  def test_keeps_document_order_for_simultaneous_weekly_measurements_without_ids
    xml = xslt(
      <<~XSL,
        <r><xsl:call-template name="qo-section">
          <xsl:with-param name="what" select="'quantity-of-deliverables'"/>
          <xsl:with-param name="title" select="'QoD'"/>
        </xsl:call-template></r>
      XSL
      <<~XML,
        <fb>
          <f><when>2024-07-03T10:00:00Z</when><what>quantity-of-deliverables</what><n_total_issues>2</n_total_issues></f>
          <f><when>2024-07-03T10:00:00Z</when><what>quantity-of-deliverables</what><n_total_issues>1</n_total_issues></f>
        </fb>
      XML
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_includes(xml.at_xpath('//script').text, 'data:[1]')
  end

  def test_keeps_the_last_finite_value_of_a_metric_in_each_week
    records = [
      ['2024-07-01', '<n_cpi>0.8</n_cpi><n_spi>1</n_spi>'],
      ['2024-07-02', '<n_cpi>1.2</n_cpi>'],
      ['2024-07-05', '<n_cpi>NaN</n_cpi><n_spi>1.5</n_spi>'],
      ['2024-07-08', '<n_cpi>INF</n_cpi>']
    ].map { |day, fields| "<f><when>#{day}T00:00:00Z</when><what>earned-value</what>#{fields}</f>" }.join
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'earned-value'\"/>" \
      "<xsl:with-param name='title' select=\"'EVA'\"/></xsl:call-template></r>",
      "<fb>#{records}</fb>", 'today' => '2024-07-09T00:00:00Z'
    )
    script = xml.xpath('//script').map(&:content).join
    assert_match(/label:'CPI',[^}]*data:\[1\.2,null\]/, script)
    assert_match(/label:'SPI',[^}]*data:\[1\.5,null\]/, script)
  end

  def test_takes_the_latest_value_of_each_metric_within_a_week
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-01T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_composite>0.5</n_composite><n_average_issue_lifetime>0.2</n_average_issue_lifetime></f>' \
      '<f><when>2024-07-03T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_average_pull_lifetime>0.3</n_average_pull_lifetime></f>' \
      '<f><when>2024-07-10T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_composite>0.6</n_composite></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    script = xml.xpath('//script').map(&:content).join
    assert_includes(script, "labels:['7/3','7/10']", xml)
    assert_includes(script, "label:'Composite',borderColor:'orange',data:[0.5,0.6]", xml)
    assert_match(/label:'Average Issue Lifetime',[^}]*data:\[0\.2,null\]/, script, xml)
    assert_match(/label:'Average Pull Lifetime',[^}]*data:\[0\.3,null\]/, script, xml)
  end

  def test_draws_every_chart_on_its_own_canvas
    %w[quality-of-service earned-value].each do |what|
      xml = xslt(
        "<r><xsl:call-template name='qo-section'>" \
        "<xsl:with-param name='what' select=\"'#{what}'\"/>" \
        "<xsl:with-param name='title' select=\"'Chart'\"/>" \
        '</xsl:call-template></r>',
        "<fb><f><when>2024-07-03T22:22:22Z</when><what>#{what}</what><n_alpha>0.1</n_alpha></f></fb>",
        'today' => '2024-09-26T04:04:04Z'
      )
      assert_equal([what], xml.xpath('//canvas/@id').map(&:value), xml)
      assert_equal([what], xml.xpath('//script').map(&:content).join.scan(/qo_render\('([^']*)'/).flatten, xml)
    end
  end

  def test_snake_case_to_title
    xml = xslt(
      '<r><xsl:value-of select="z:snake-case-to-title(\'average_issue_lifetime\')"/></r>',
      '
      <fb>
        <f>
          <when>2024-08-03T22:22:22.8492Z</when>
          <what>quality-of-service</what>
        </f>
      </fb>
      ',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('Average Issue Lifetime', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_regular
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2024-07-15T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2024-W29', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_year_boundary_dec31
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2023-12-31T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2023-W52', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_jan1
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2024-01-01T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2024-W01', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_dec25
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2023-12-25T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2023-W52', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_friday
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2023-12-29T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2023-W52', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_saturday
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2023-12-30T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2023-W52', xml.xpath('//r/text()').to_s.strip)
  end

  def test_iso_week_sunday_dec31_two_thousand_twenty_four
    xml = xslt('<r><xsl:value-of select="z:iso-week(xs:dateTime(\'2024-12-29T00:00:00Z\'))"/></r>', '<fb/>')
    assert_equal('2024-W52', xml.xpath('//r/text()').to_s.strip)
  end

  def test_chart_arrays_follow_timestamp_instants
    facts = [
      '<f><what>metric</what><when>2024-06-03T00:30:00+03:00</when>' \
      '<n_value>10</n_value><n_other>100</n_other></f>',
      '<f><what>metric</what><when>2024-06-02T23:00:00Z</when>' \
      '<n_value>20</n_value><n_other>200</n_other></f>'
    ]
    series = { 'Value' => %w[10 20], 'Other' => %w[100 200] }
    [facts, facts.reverse].each do |ordered|
      xml = xslt(
        "<r><xsl:call-template name='qo-section'>" \
        "<xsl:with-param name='what' select=\"'metric'\"/>" \
        "<xsl:with-param name='title' select=\"'Metric'\"/>" \
        '</xsl:call-template></r>',
        "<fb>#{ordered.join}</fb>",
        'today' => '2024-06-04T00:00:00Z'
      )
      js = xml.xpath('//script').map(&:content).join
      assert_equal(['6/3', '6/2'], js.match(/labels:\s*\[([^\]]+)\]/)[1].scan(/'([^']+)'/).flatten)
      assert_equal(['3 JUN 2024', '2 JUN 2024'], js.match(/fullDates:\s*\[([^\]]+)\]/)[1].scan(/'([^']+)'/).flatten)
      series.each do |label, expected|
        data = js.match(/label:\s*'#{label}'.*?data:\s*\[([^\]]+)\]/m)[1]
        assert_equal(expected, data.split(',').map(&:strip))
      end
    end
  end

  def test_non_numeric_metric_values_are_not_emitted_as_javascript
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>' \
      '<n_composite>0]}]});alert(document.domain);}); //</n_composite></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    script = xml.xpath('//script').map(&:content).join
    assert_match(/data:\[null\]/, script)
    refute_includes(script, 'alert(document.domain)')
  end

  def test_emits_scientific_notation_metric_values
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>' \
      '<n_composite>1.0e-05</n_composite><n_alpha>1.5E+3</n_alpha>' \
      '<n_nan>NaN</n_nan><n_inf>INF</n_inf></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    script = xml.xpath('//script').map(&:content).join
    refute_match(/label:'Composite',[^}]*data:\[null\]/, script, script)
    refute_match(/label:'Alpha',[^}]*data:\[null\]/, script, script)
    assert_match(/label:'Composite',[^}]*data:\[(?:0\.00001|1\.0[eE]-5)\]/, script, script)
    assert_match(/label:'Alpha',[^}]*data:\[1500\]/, script, script)
    assert_match(/label:'Nan',[^}]*data:\[null\]/, script, script)
    assert_match(/label:'Inf',[^}]*data:\[null\]/, script, script)
  end

  def test_draws_one_value_of_a_multi_valued_metric
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      "<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>
      <n_composite>\n  <v>0.5</v>\n  <v>0.7</v>\n</n_composite></f></fb>",
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_match(/data:\[0\.5\]/, xml.xpath('//script').map(&:content).join)
  end

  def test_keeps_the_before_block_out_of_a_paragraph
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      "<xsl:with-param name='before'><p class='darkred'>Nope.</p></xsl:with-param>" \
      '</xsl:call-template></r>',
      '<fb>
        <f>
          <when>2024-07-03T22:22:22Z</when>
          <what>quality-of-service</what>
          <n_composite>0.5</n_composite>
        </f>
      </fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_empty(xml.xpath('//p//p'), xml)
    assert_equal(1, xml.xpath('//p[.="Nope."]').size, xml)
  end

  def test_inline_js_syntax_in_generated_html
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      '<fb>
        <f>
          <when>2024-07-03T22:22:22Z</when>
          <what>quality-of-service</what>
          <n_composite>0.5</n_composite>
          <n_average_issue_lifetime>-0.3</n_average_issue_lifetime>
        </f>
        <f>
          <when>2024-06-23T22:22:22Z</when>
          <what>quality-of-service</what>
          <n_composite>0.8</n_composite>
          <n_average_issue_lifetime>0.1</n_average_issue_lifetime>
        </f>
      </fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    scripts = xml.xpath('//script[not(@src)]').map { |s| s.content.strip }.reject(&:empty?)
    refute_empty(scripts, 'Expected non-empty inline scripts to be generated')
    scripts.each_with_index do |js, idx|
      Dir.mktmpdir do |dir|
        file = File.join(dir, "test_#{idx}.js")
        File.write(file, js)
        output = `node --check #{Shellwords.escape(file)} 2>&1`
        assert_predicate(
          $CHILD_STATUS, :success?,
          "JS syntax error in script ##{idx}: #{$CHILD_STATUS}\n#{output}\nContent: #{js}"
        )
      end
    end
  end

  def test_names_cpi_and_spi_in_capitals
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'earned-value'\"/>" \
      "<xsl:with-param name='title' select=\"'X'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-03T22:22:22Z</when><what>earned-value</what>' \
      '<n_cpi>0.9</n_cpi><n_spi>0.8</n_spi></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    js = xml.xpath('//script').map(&:content).join
    assert_includes(js, "label:'CPI'", xml)
    assert_includes(js, "label:'SPI'", xml)
    refute_includes(js[/\{label:'CPI'[^}]*\}/], 'hidden:true', xml)
    refute_includes(js[/\{label:'SPI'[^}]*\}/], 'hidden:true', xml)
  end

  def test_shows_fact_taken_exactly_at_today_as_last_point
    script = qos_two_weeks
    assert_includes(script, "labels:['9/10','9/26']", 'the point taken at today is missing')
    assert_includes(script, "fullDates:['10 SEP 2024','26 SEP 2024']", 'the full date of today is missing')
    assert_includes(script, "label:'Composite',borderColor:'orange',data:[0.6,0.5]", 'the value at today is missing')
  end

  def test_orders_datasets_by_metric_name
    labels = qos_two_weeks.scan(/label:'([^']+)'/).flatten
    assert_equal(%w[Alpha Beta Composite Gamma], labels, 'the datasets are not in the order of their names')
  end

  def test_gives_each_metric_its_fixed_hue
    hues = qos_two_weeks.scan(/label:'([^']+)',borderColor:chroma\.hsl\((\d+),/).to_h
    assert_equal({ 'Alpha' => '138', 'Beta' => '275', 'Gamma' => '190' }, hues, 'the hues of the lines moved')
  end

  def test_hides_secondary_metrics_by_default
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-03T22:22:22Z</when><what>quality-of-service</what>' \
      '<n_composite>0.5</n_composite><n_average_issue_lifetime>0.2</n_average_issue_lifetime></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    script = xml.xpath('//script').map(&:content).join
    assert_match(/\{label:'Composite'[^}]*\}/, script, xml)
    assert_match(/\{label:'Average Issue Lifetime'[^}]*\}/, script, xml)
    assert_includes(script[/\{label:'Average Issue Lifetime'[^}]*\}/], 'hidden:true', xml)
    refute_includes(script[/\{label:'Composite'[^}]*\}/], 'hidden:true', xml)
  end

  def test_hides_a_secondary_metric_even_when_its_color_is_configured
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      "<xsl:with-param name='colors' select=\"'n_average_issue_lifetime:red'\"/>" \
      '</xsl:call-template></r>',
      '<fb><f><when>2024-07-01T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_average_issue_lifetime>0.2</n_average_issue_lifetime></f>' \
      '<f><when>2024-07-09T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_average_issue_lifetime>0.3</n_average_issue_lifetime></f></fb>',
      'today' => '2024-09-26T04:04:04Z'
    )
    series = xml.xpath('//script').map(&:content).join[/\{label:'Average Issue Lifetime'[^}]*\}/]
    refute_nil(series, xml)
    assert_includes(series, "borderColor:'red'", xml)
    assert_includes(series, 'hidden:true', xml)
    assert_includes(series, 'data:[0.2,0.3]', xml)
  end

  private

  def service_series(source)
    xml = xslt(<<~XSL, source, 'today' => '2024-07-18T00:00:00Z')
      <r><xsl:call-template name="qo-section">
        <xsl:with-param name="what" select="'quality-of-service'"/>
        <xsl:with-param name="title" select="'QoS'"/>
      </xsl:call-template></r>
    XSL
    xml.at_xpath('//script').text.scan(/label:'([^']+)'[^}]*data:\[([^\]]+)\]/).to_h
  end

  def qos_two_weeks
    facts =
      '<f><when>2024-09-10T10:00:00Z</when><what>quality-of-service</what>' \
      '<n_gamma>0.2</n_gamma><n_beta>0.1</n_beta><n_alpha>0.4</n_alpha><n_composite>0.6</n_composite></f>' \
      '<f><when>2024-09-26T04:04:04Z</when><what>quality-of-service</what>' \
      '<n_gamma>0.3</n_gamma><n_beta>0.2</n_beta><n_alpha>0.1</n_alpha><n_composite>0.5</n_composite></f>'
    xml = xslt(
      "<r><xsl:call-template name='qo-section'>" \
      "<xsl:with-param name='what' select=\"'quality-of-service'\"/>" \
      "<xsl:with-param name='title' select=\"'QoS'\"/>" \
      '</xsl:call-template></r>',
      "<fb>#{facts}</fb>",
      'today' => '2024-09-26T04:04:04Z'
    )
    xml.xpath('//script').map(&:content).join
  end
end
