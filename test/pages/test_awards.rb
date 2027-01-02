# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'loog'
require 'nokogiri'
require 'open3'
require 'qbash'
require_relative '../test__helper'

class TestAwards < Minitest::Test
  def test_keeps_award_recipients_with_the_same_numeric_id_on_different_providers_separate
    facts = <<~XML
      <fb>
        <f><what>who-has-name</what><where>github</where><who>42</who><name>alice</name>
          <when>2024-06-01T00:00:00Z</when></f>
        <f><what>who-has-name</what><where>gitlab</where><who>42</who><name>shared</name>
          <when>2024-06-02T00:00:00Z</when></f>
        <f><what>who-has-name</what><where>bitbucket</where><who>42</who><name>shared</name>
          <when>2024-06-02T00:00:00Z</when></f>
        <f><where><v>github</v><v>gitlab</v></where><who>42</who><is_human>1</is_human>
          <when>2024-06-04T00:00:00Z</when><award>10</award></f>
        <f><where>gitlab</where><who>42</who><is_human>1</is_human><when>2024-06-04T00:00:00Z</when><award>20</award></f>
        <f><where>bitbucket</where><who>42</who><is_human>1</is_human><when>2024-06-04T00:00:00Z</when><award>10</award></f>
        <f><where>gitlab</where><who>91</who><is_human>1</is_human><when>2024-06-04T00:00:00Z</when><award>1</award></f>
        <f><where>bitbucket</where><who>91</who><is_human>1</is_human><when>2024-06-04T00:00:00Z</when><award>2</award></f>
        <f><what>reconciliation</what><where>github</where><who>42</who><when>2024-06-05T00:00:00Z</when>
          <since>2024-06-01T00:00:00Z</since><awarded>10</awarded><payout>6</payout><balance>4</balance></f>
        <f><what>reconciliation</what><where>gitlab</where><who>42</who><when>2024-06-05T00:00:00Z</when>
          <since>2024-06-01T00:00:00Z</since><awarded>20</awarded><payout>15</payout><balance>5</balance></f>
      </fb>
    XML
    xml = xslt(
      '<xsl:apply-imports/>', facts,
      'today' => '2024-06-06T00:00:00Z', 'name' => 'test', 'logo' => '', 'url' => '', 'version' => '1',
      'latest-version' => '1', 'fbe' => '1', 'adless' => 'true', 'css' => '', 'js' => '',
      'css-links' => '', 'js-links' => ''
    )
    rows =
      xml.xpath('//table[@id="awards"]/tbody/tr[not(@class)]').to_h do |row|
        [row.at_xpath('td[2]/span').text.strip, row]
      end
    labels = ['#91 (bitbucket)', '#91 (gitlab)', '@alice', '@shared (bitbucket)', '@shared (gitlab)']
    assert_equal(labels, rows.keys.sort)
    balances =
      rows.transform_values do |row|
        row.xpath('td[position() > last()-2]').map { |cell| cell.text.strip.sub('+', '') }
      end
    assert_equal(%w[10 4], balances['@alice'])
    assert_equal(%w[20 5], balances['@shared (gitlab)'])
    assert_equal(['10', ''], balances['@shared (bitbucket)'])
    assert_equal(['1', ''], balances['#91 (gitlab)'])
    assert_equal(['2', ''], balances['#91 (bitbucket)'])
    assert_equal('https://github.com/alice', rows['@alice'].at_xpath('td[@class="avatar"]/a')['href'])
    rows.except('@alice').each_value do |row|
      assert_empty(row.xpath('td[@class="avatar"]/* | td[2]/span/a'))
    end
    assert_includes(xml.at_css('meta[name="description"]')['content'], '5 contributors')
  end

  def test_combines_login_case_variants_in_awards_and_reconciliations
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><who_name>Alice</who_name><award>3</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>
          <f><who_name>alice</who_name><award>5</award><is_human>1</is_human><when>2024-06-02T00:00:00Z</when></f>
          <f><what>reconciliation</what><who_name>ALICE</who_name><when>2024-06-03T00:00:00Z</when>
             <since>2024-05-31T00:00:00Z</since><awarded>0</awarded><payout>0</payout><balance>10</balance></f>
        </fb>
      XML
      'today' => '2024-06-04T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(1, rows.size)
    assert_equal('@Alice', rows.first.at_xpath('./td[2]/span/a').text)
    assert_equal('+8', rows.first.at_xpath('./td[last()-1]').text.strip)
    assert_equal('18', rows.first.at_xpath('./td[last()]').text.strip)
  end

  def test_uses_the_first_nonblank_value_of_an_identity_name
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><what>who-has-name</what><who>42</who>' \
      '<name><v> </v><v>alice</v><v>secondary</v></name></f>' \
      '<f><who>42</who><award>5</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f></fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    link = xml.at_xpath('//tbody/tr/td[@class="avatar"]/a')
    assert_equal('https://github.com/alice', link['href'], xml)
    assert_equal('@alice', link.at_xpath('img')['alt'], xml)
  end

  def test_an_imported_identity_with_padding_links_to_the_contributors_profile_and_avatar
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><what>who-has-name</what><who>42</who><name>  alice-b &#x9;</name></f>' \
      '<f><who>42</who><award>5</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f></fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    avatar = xml.at_xpath('//td[@class="avatar"]/a/img')
    assert_equal('https://github.com/alice-b.png?size=64', avatar['src'])
    assert_equal('@alice-b', avatar['alt'])
    assert_equal('https://github.com/alice-b', xml.at_xpath('//td/span/a')['href'])
  end

  def test_keeps_the_known_login_when_a_newer_identity_has_no_name
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><what>who-has-name</what><who>42</who><name>alice</name><when>2024-06-01T00:00:00Z</when></f>
          <f><what>who-has-name</what><who>42</who><when>2024-06-02T00:00:00Z</when></f>
          <f><who>42</who><who_name>alice</who_name><is_human>1</is_human><award>2</award>
            <when>2024-06-03T00:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-04T00:00:00Z'
    )
    link = xml.at_xpath('//tbody/tr/td[2]/span/a')
    assert_equal('@alice', link.text)
    assert_equal('https://github.com/alice', link['href'])
  end

  def test_keeps_owed_rows_by_id_after_a_login_change_without_recent_awards
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb>' \
      '<f><what>who-has-name</what><who>42</who><name>new-login</name>' \
      '<when>2024-05-21T00:00:00Z</when></f>' \
      '<f><what>reconciliation</what><who>42</who><who_name>old-login</who_name>' \
      '<when>2024-05-20T00:00:00Z</when><since>2024-05-01T00:00:00Z</since>' \
      '<awarded>0</awarded><payout>0</payout><balance>30</balance></f>' \
      '<f><what>reconciliation</what><who_name>new-login</who_name>' \
      '<when>2024-05-20T00:00:00Z</when><since>2024-05-01T00:00:00Z</since>' \
      '<awarded>0</awarded><payout>0</payout><balance>50</balance></f>' \
      '<f><is_human>1</is_human><who>7</who><who_name>active</who_name>' \
      '<when>2024-06-30T00:00:00Z</when><award>1</award></f></fb>',
      'today' => '2024-07-01T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(3, rows.size, xml)
    renamed = rows.find { |row| row.at_xpath('./td[1]')['title'] == '42' }
    assert_equal('@new-login', renamed.at_xpath('./td[2]/span/a').text, xml)
    assert_equal('30', renamed.at_xpath('./td[last()]').text.strip, xml)
    fallback = rows.find { |row| row.at_xpath('./td[1]')['title'] == '' }
    assert_equal('50', fallback.at_xpath('./td[last()]').text.strip, xml)
  end

  def test_groups_awards_by_user_id_and_shows_latest_login
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>who-has-name</what>
          <who>42</who>
          <name>old-login</name>
          <when>2024-05-01T00:00:00Z</when>
        </f>
        <f>
          <what>who-has-name</what>
          <who>42</who>
          <name>new-login</name>
          <when>2024-05-30T00:00:00Z</when>
        </f>
        <f>
          <what>reconciliation</what>
          <who>42</who>
          <who_name>old-login</who_name>
          <when>2024-05-29T00:00:00Z</when>
          <since>2024-05-01T00:00:00Z</since>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>10</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>42</who>
          <who_name>old-login</who_name>
          <when>2024-05-30T00:00:00Z</when>
          <award>40</award>
        </f>
        <f>
          <is_human>1</is_human>
          <who>42</who>
          <who_name>new-login</who_name>
          <when>2024-06-01T00:00:00Z</when>
          <award>60</award>
        </f>
      </fb>
      ',
      'today' => '2024-06-02T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(1, rows.size, xml)
    assert_equal('@new-login', rows.first.at_xpath('./td[2]/span/a').text, xml)
    assert_equal('110', rows.first.at_xpath('./td[last()]').text.strip, xml)
  end

  def test_keeps_idless_awards_separate_from_a_reused_login
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <is_human>1</is_human>
          <who>42</who>
          <who_name>shared-login</who_name>
          <when>2024-06-01T00:00:00Z</when>
          <award>40</award>
        </f>
        <f>
          <is_human>1</is_human>
          <who_name>shared-login</who_name>
          <when>2024-06-01T00:00:00Z</when>
          <award>60</award>
        </f>
      </fb>
      ',
      'today' => '2024-06-02T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(2, rows.size, xml)
    assert_equal([40, 60], rows.map { |row| row.at_xpath('./td[last()]').text.to_i }.sort, xml)
    rows.each do |row|
      details = toggled_rows(xml, row.at_xpath('./td[2]/a[@onclick]'))
      assert_equal(1, details.size, xml)
      assert_equal(row.at_xpath('./td[last()]').text.strip, details.first.at_xpath('./td/a | ./td/span').text.strip)
    end
  end

  def test_keeps_reconciliations_separate_when_only_one_user_has_an_id
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>reconciliation</what><who>42</who><who_name>shared-login</who_name>
          <when>2024-05-31T00:00:00Z</when><since>2024-05-01T00:00:00Z</since>
          <awarded>0</awarded><payout>0</payout><balance>10</balance>
        </f>
        <f>
          <what>reconciliation</what><who_name>shared-login</who_name>
          <when>2024-05-31T00:00:00Z</when><since>2024-05-01T00:00:00Z</since>
          <awarded>0</awarded><payout>0</payout><balance>20</balance>
        </f>
        <f>
          <is_human>1</is_human><who>42</who><who_name>shared-login</who_name>
          <when>2024-06-01T00:00:00Z</when><award>40</award>
        </f>
        <f>
          <is_human>1</is_human><who_name>shared-login</who_name>
          <when>2024-06-01T00:00:00Z</when><award>60</award>
        </f>
      </fb>
      ',
      'today' => '2024-06-02T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(2, rows.size, xml)
    assert_equal(
      [[40, 50], [60, 80]],
      rows.map { |row| row.xpath('./td[position() >= last() - 1]').map { |cell| cell.text.to_i } }.sort,
      xml
    )
  end

  def test_fn_payables
    xml = xslt(
      "<xsl:copy-of select=\"z:payables('dude')\"/>",
      "
      <fb>
        <f>
          <what>reconciliation</what>
          <when>#{(Time.now - (60 * 60)).utc.iso8601}</when>
          <since>#{(Time.now - (50 * 60 * 60)).utc.iso8601}</since>
          <who_name>dude</who_name>
          <awarded>100</awarded>
          <payout>70</payout>
          <balance>30</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{(Time.now - (10 * 60 * 60)).utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>40</award>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{(Time.now - (10 * 60 * 60)).utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>60</award>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{Time.now.utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>25</award>
        </f>
      </fb>
      ",
      'today' => Time.now.utc.iso8601
    )
    assert_equal('55', xml.xpath('/td/text()').to_s, xml)
  end

  def test_fn_payables_out_of_window
    xml = xslt(
      "<xsl:copy-of select=\"z:payables('dude')\"/>",
      "
      <fb>
        <f>
          <what>reconciliation</what>
          <when>#{(Time.now - (60 * 60)).utc.iso8601}</when>
          <since>#{(Time.now - (1000 * 60 * 60)).utc.iso8601}</since>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>20</payout>
          <balance>10</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{(Time.now - (999 * 60 * 60)).utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>40</award>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{Time.now.utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>25</award>
        </f>
      </fb>
      ",
      'today' => Time.now.utc.iso8601
    )
    assert_equal('75', xml.xpath('/td/text()').to_s, xml)
  end

  def test_fn_payables_ignores_reconciliations_after_report_date
    xml = xslt(
      "<xsl:copy-of select=\"z:payables('dude')\"/>",
      '
      <fb>
        <f>
          <what>reconciliation</what>
          <when>2024-05-31T00:00:00Z</when>
          <since>2024-05-01T00:00:00Z</since>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>0</balance>
        </f>
        <f>
          <what>reconciliation</what>
          <when>2024-06-03T00:00:00Z</when>
          <since>2024-06-03T00:00:00Z</since>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>99</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>2024-06-01T00:00:00Z</when>
          <who_name>dude</who_name>
          <award>10</award>
        </f>
      </fb>
      ',
      'today' => '2024-06-02T00:00:00Z'
    )
    assert_equal('10', xml.xpath('/td/text()').to_s, xml)
  end

  def test_fn_payables_with_few_reconciliations
    xml = xslt(
      "<xsl:copy-of select=\"z:payables('dude')\"/>",
      "
      <fb>
        <f>
          <what>reconciliation</what>
          <when>#{(Time.now - (100 * 60 * 60)).utc.iso8601}</when>
          <since>#{(Time.now - (200 * 60 * 60)).utc.iso8601}</since>
          <who_name>dude</who_name>
          <awarded>400</awarded>
          <payout>230</payout>
          <balance>-120</balance>
        </f>
        <f>
          <what>reconciliation</what>
          <when>#{(Time.now - (60 * 60)).utc.iso8601}</when>
          <since>#{(Time.now - (50 * 60 * 60)).utc.iso8601}</since>
          <who_name>dude</who_name>
          <awarded>100</awarded>
          <payout>70</payout>
          <balance>30</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{(Time.now - (10 * 60 * 60)).utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>40</award>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{(Time.now - (10 * 60 * 60)).utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>60</award>
        </f>
        <f>
          <is_human>1</is_human>
          <when>#{Time.now.utc.iso8601}</when>
          <who_name>dude</who_name>
          <award>25</award>
        </f>
      </fb>
      ",
      'today' => Time.now.utc.iso8601
    )
    assert_equal('55', xml.xpath('/td/text()').to_s, xml)
  end

  def test_fn_payables_uses_latest_reconciliation_when_facts_are_out_of_order
    xml = xslt(
      "<xsl:copy-of select=\"z:payables('dude')\"/>",
      "
      <fb>
        <f>
          <what>reconciliation</what>
          <when>
            <v>2024-09-20T00:00:00Z</v>
            <v>2024-09-20T00:00:00Z</v>
          </when>
          <since>2024-09-19T00:00:00Z</since>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>30</balance>
        </f>
        <f>
          <what>reconciliation</what>
          <when>2024-09-10T00:00:00Z</when>
          <since>2024-09-01T00:00:00Z</since>
          <who_name>dude</who_name>
          <awarded>100</awarded>
          <payout>70</payout>
          <balance>0</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>2024-09-21T00:00:00Z</when>
          <who_name>dude</who_name>
          <award>25</award>
        </f>
      </fb>
      ",
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('55', xml.xpath('/td/text()').to_s, xml)
  end

  def test_compares_calendar_dates_with_reimported_utc_reconciliation_starts
    xml = xslt(
      <<~XSL,
        <r>
          <amount><xsl:value-of select="z:payable('42', 'alice')"/></amount>
          <xsl:apply-templates select="/" mode="awards"/>
        </r>
      XSL
      <<~XML,
        <fb>
          <f><who>42</who><is_human>1</is_human><when t="S">2024-06-01</when><award>3</award></f>
          <f><who>42</who><is_human>1</is_human><when t="S">2024-06-02</when><award>12</award></f>
          <f><what>reconciliation</what><who>42</who><when>2024-06-01T13:00:00Z</when>
            <since t="S">2024-06-01 00:00:00 UTC</since><awarded>0</awarded><payout>0</payout><balance>0</balance></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z'
    )
    assert_equal('12', xml.at_xpath('/r/amount').text)
    assert_equal(['+15', '12'], xml.xpath('//tbody/tr[1]/td').map { |cell| cell.text.strip }.last(2))
    assert_includes(xml.at_xpath('//tbody/tr[td[2]="Payouts:"]/td/span')['title'], '2024-06-01')
  end

  def test_reads_whole_days_from_a_floating_point_policy
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><what>pmp</what><area>hr</area><days_of_running_balance t="F">7.0</days_of_running_balance></f>
          <f><who>7</who><is_human>1</is_human><when>2024-06-03T12:00:00Z</when><award>20</award></f>
          <f><who>7</who><is_human>1</is_human><when>2024-06-10T11:00:01Z</when><award>3</award></f>
        </fb>
      XML
      'today' => '2024-06-10T12:00:00Z'
    )
    assert_equal('3', xml.at_xpath('//tfoot/tr/td[last()]')['data-text'], xml)
    assert_equal(1, xml.xpath('//thead/tr/th[starts-with(text(), "w")]').size, xml)
  end

  def test_computes_week_boundaries_per_column_instead_of_per_award
    awards =
      Array.new(8) do
        '<f><who>7</who><award>10</award><when>2024-06-01T00:00:00Z</when><is_human>1</is_human></f>'
      end
    Dir.mktmpdir do |dir|
      input = File.join(dir, 'awards.xml')
      sheet = File.join(dir, 'awards.xsl')
      profile = File.join(dir, 'profile.html')
      File.write(input, "<fb>#{awards.join}</fb>")
      File.write(sheet, xsl_document('<r><xsl:apply-templates select="/" mode="awards"/></r>'))
      output, error, status = Open3.capture3(
        'java', '-cp', File.join(__dir__, '../../target/*'), 'net.sf.saxon.Transform',
        "-s:#{input}", "-xsl:#{sheet}", "-TP:#{profile}", 'today=2024-06-02T00:00:00Z'
      )
      assert_predicate(status, :success?, error)
      table = Nokogiri::XML(output)
      assert_equal('80', table.at_xpath('//tfoot/tr/td[last()]')['data-text'])
      weeks = table.xpath('//thead//th[starts-with(., "w")]').size
      calls = Nokogiri::HTML(File.read(profile)).at_xpath('//td[.="xsl:function z:monday"]/following-sibling::td[1]')
      refute_nil(calls)
      assert_operator(calls.text.to_i, :<=, 2 * weeks)
    end
  end

  def test_fn_monday
    xml = xslt(
      '<r><xsl:value-of select="z:monday(1)"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>7</days_of_running_balance>
        </f>
      </fb>
      ',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('2024-09-23Z', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_in_week
    xml = xslt(
      '<r><xsl:value-of select="z:in-week(xs:dateTime(\'2024-09-20T04:04:04Z\'), 1)"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>14</days_of_running_balance>
        </f>
      </fb>
      ',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('true', xml.xpath('/r/text()').to_s, xml)
  end

  def test_names_the_week_across_new_year
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>28</days_of_running_balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2026-01-15T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '2026-01-19T00:00:00Z'
    )
    th = xml.xpath('//thead/tr/th[3]').first
    assert_equal('w1', th.text.strip, xml)
    assert_includes(th['title'], 'Week #1 in 2026', xml)
  end

  def test_sorts_award_details_by_instant
    facts = [
      ['utc', '2024-06-01T00:00:00Z'],
      ['positive offset', '2024-06-01T00:30:00+03:00'],
      ['negative offset', '2024-05-31T23:00:00-02:00']
    ].map do |reason, timestamp|
      "
      <f>
        <is_human>1</is_human>
        <who>1</who>
        <who_name>dude</who_name>
        <award>10</award>
        <why>#{reason}</why>
        <when>#{timestamp}</when>
      </f>
      "
    end.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      "<fb>#{facts}</fb>",
      'today' => '2024-06-02T00:00:00Z'
    )
    assert_equal(
      ['positive offset', 'utc', 'negative offset'],
      xml.xpath('//tr[contains(@class, "p_dude")]/td[2]').map(&:text),
      xml
    )
  end

  def test_sums_awards_of_everybody_in_the_total_row
    facts = [
      ['1', 'alice', '30', '2026-10-14T00:00:00Z'],
      ['2', 'bob', '20', '2026-10-21T00:00:00Z']
    ].map do |id, name, amount, timestamp|
      "<f><is_human>1</is_human><who>#{id}</who><who_name>#{name}</who_name>" \
        "<award>#{amount}</award><when>#{timestamp}</when></f>"
    end.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      "<fb><f><what>pmp</what><area>hr</area><days_of_running_balance>14</days_of_running_balance></f>#{facts}</fb>",
      'today' => '2026-10-22T12:00:00Z'
    )
    assert_equal(
      %w[+30 +20 +50],
      xml.xpath("//table[@id='awards']/tfoot/tr/td[position() > 2]/span").map(&:text),
      xml
    )
  end

  def test_sorts_programmers_by_their_total_awards
    facts = [
      [1, 'alpha', '1', '2024-06-01T00:00:00Z'],
      [1, 'alpha', '100', '2024-05-31T00:00:00Z'],
      [2, 'beta', '50', '2024-05-30T00:00:00Z']
    ].map do |id, name, amount, timestamp|
      "<f><is_human>1</is_human><who>#{id}</who><who_name>#{name}</who_name>" \
        "<award>#{amount}</award><when>#{timestamp}</when></f>"
    end.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      "<fb>#{facts}</fb>",
      'today' => '2024-06-02T00:00:00Z'
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    assert_equal(%w[alpha beta], rows.map { |row| row.at_xpath('./td[2]/span/a').text.delete_prefix('@') })
  end

  def test_sums_awards_of_each_programmer_in_his_own_row
    facts = [
      ['1', 'alice', '30', '2026-10-14T00:00:00Z'],
      ['2', 'bob', '20', '2026-10-21T00:00:00Z']
    ].map do |id, name, amount, timestamp|
      "<f><is_human>1</is_human><who>#{id}</who><who_name>#{name}</who_name>" \
        "<award>#{amount}</award><when>#{timestamp}</when></f>"
    end.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      "<fb><f><what>pmp</what><area>hr</area><days_of_running_balance>14</days_of_running_balance></f>#{facts}</fb>",
      'today' => '2026-10-22T12:00:00Z'
    )
    {
      'alice' => ['+30', "\u2014", '+30'],
      'bob' => ["\u2014", '+20', '+20']
    }.each do |name, cells|
      row = xml.at_xpath("//table[@id='awards']/tbody/tr[td[2]/span/a = '@#{name}']")
      assert_equal(cells, row.xpath('./td[position() > 2]/span').map(&:text), xml)
    end
  end

  def test_fn_in_week_takes_midnight_of_monday
    xml = xslt(
      '<r><xsl:value-of select="z:in-week(xs:dateTime(\'2024-09-23T00:00:00Z\'), 2)"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>14</days_of_running_balance>
        </f>
      </fb>
      ',
      'today' => '2024-09-26T04:04:04Z'
    )
    assert_equal('true', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_award
    {
      42 => ['darkgreen', '+42'],
      0 => ['lightgray', '&#x2014;'],
      -7 => ['darkred', '-7']
    }.each do |k, v|
      xml = xslt("<xsl:copy-of select='z:award(#{k})'/>", '<fb/>')
      assert_equal(v[0], xml.xpath('/span/@class').to_s, xml)
      assert_equal(v[1], xml.xpath('/span/text()').to_s, xml)
    end
  end

  def test_programmer_rejects_non_github_href
    now = Time.now.utc.iso8601
    xml = xslt(
      "<r><xsl:call-template name=\"programmer\">
        <xsl:with-param name=\"id\" select=\"'x'\"/>
        <xsl:with-param name=\"name\" select=\"'dude'\"/>
      </xsl:call-template></r>",
      "
      <fb>
        <f>
          <is_human>1</is_human>
          <when>#{now}</when>
          <who>x</who>
          <who_name>dude</who_name>
          <award>25</award>
          <why>evil</why>
          <href>javascript:alert(1)</href>
        </f>
      </fb>
      ",
      'today' => now
    )
    assert_includes(xml.xpath('//tr').text, 'evil', xml)
    assert_empty(xml.xpath("//a[starts-with(@href, 'javascript:')]"), xml)
  end

  def test_payables_accept_multi_valued_since
    xml = xslt(
      "<r><xsl:copy-of select=\"z:payables('dude')\"/></r>",
      '
      <fb>
        <f>
          <what>reconciliation</what>
          <when>2026-09-18T10:00:00Z</when>
          <since><v>2026-09-01T00:00:00Z</v><v>2026-09-02T00:00:00Z</v></since>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>0</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <when>2026-09-10T10:00:00Z</when>
          <who_name>dude</who_name>
          <award>25</award>
        </f>
      </fb>
      ',
      'today' => '2026-09-19T04:04:04Z'
    )
    assert_equal('25', xml.xpath('/r/td').text.strip, xml)
  end

  def test_counts_only_awards_known_by_the_cutoff_in_the_empty_window_message
    template = "<r><xsl:apply-templates select='/' mode='awards'/></r>"
    options = { 'today' => '2024-07-05T00:00:00+02:00' }
    later = '<f><is_human>1</is_human><award>10</award><when>2024-07-04T22:00:01Z</when></f>'
    old = '<f><is_human>1</is_human><award>7</award><when>2023-01-01T00:00:00Z</when></f>'
    both = xslt(template, "<fb>#{old}#{later}</fb>", options)
    assert_includes(both.xpath('//p').text, 'there is 1 award in total', both)
    future = xslt(template, "<fb>#{later}</fb>", options)
    assert_includes(future.xpath('//p').text, 'No awards since', future)
    refute_includes(future.xpath('//p').text, 'in total', future)
  end

  def test_says_one_day_and_one_award_without_a_plural
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>1</days_of_running_balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2024-06-01T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    text = xml.xpath('//p[@class="darkred"]').text
    assert_includes(text, '(1 day before today)', xml)
    assert_includes(text, 'there is 1 award in total', xml)
  end

  def test_starts_awards_with_a_heading
    [
      '<fb/>',
      '<fb><f><is_human>1</is_human><who>1</who><who_name>jeff</who_name><award>10</award>' \
      '<when>2024-07-02T00:00:00Z</when></f></fb>'
    ].each do |fb|
      xml = xslt("<r><xsl:apply-templates select='/' mode='awards'/></r>", fb, 'today' => '2024-07-05T00:00:00Z')
      assert_equal('Awards', xml.xpath('/r/*[1][self::h2]').text.strip, xml)
    end
  end

  def test_says_awards_for_zero_and_award_for_one
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>alice</who_name>
          <award>20</award>
          <when>2026-10-14T10:00:00Z</when>
        </f>
        <f>
          <what>reconciliation</what>
          <who>2</who>
          <who_name>dave</who_name>
          <when>2026-10-06T00:00:00Z</when>
          <since>2026-08-01T00:00:00Z</since>
          <awarded>100</awarded>
          <balance>130</balance>
          <payout>70</payout>
        </f>
      </fb>
      ',
      'today' => '2026-10-16T12:00:00Z'
    )
    cells = xml.xpath('//tbody/tr/td[2]').map { |td| td.text.gsub(/\s+/, ' ').strip }
    assert_includes(cells, '@alice (1 award)', xml)
    assert_includes(cells, '@dave (0 awards)', xml)
  end

  def test_names_equal_award_links_by_recipient_and_reason
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><who>1</who><who_name>alice</who_name><award>7</award><is_human>1</is_human>
            <why>Fix #11</why><href>https://github.com/org/repo/issues/11</href><when>2024-06-01T00:00:00Z</when></f>
          <f><who>1</who><who_name>alice</who_name><award>7</award><is_human>1</is_human>
            <why>Fix #12</why><href>https://github.com/org/repo/issues/12</href><when>2024-06-01T01:00:00Z</when></f>
          <f><who>2</who><who_name>bob</who_name><award>7</award><is_human>1</is_human>
            <why>Fix #13</why><href>https://github.com/org/repo/issues/13</href><when>2024-06-01T02:00:00Z</when></f>
          <f><who>2</who><who_name>bob</who_name><award>7</award><is_human>1</is_human>
            <why>Fix #14</why><href>https://github.com/org/repo/issues/14</href><when>2024-06-01T03:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z'
    )
    links = xml.xpath('//tbody//a[@aria-expanded or starts-with(@href, "https://github.com/org/repo/")]')
    assert_equal(['2 awards', '+7', '+7'] * 2, links.map { |link| link.text.strip })
    labels =
      links.map do |link|
        link['aria-labelledby'].to_s.split.map do |id|
          nodes = xml.xpath("//*[@id='#{id}']")
          assert_equal(1, nodes.size)
          nodes.first.text.strip
        end.join(' ')
      end
    assert_equal(
      [
        '2 awards @alice', '+7 @alice Fix #11', '+7 @alice Fix #12',
        '2 awards @bob', '+7 @bob Fix #13', '+7 @bob Fix #14'
      ],
      labels
    )
  end

  def test_ties_the_awards_link_to_the_hidden_rows_of_each_programmer
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>1</who><who_name>alice</who_name><award>20</award>' \
      '<when>2026-10-13T10:00:00Z</when></f>' \
      '<f><is_human>1</is_human><who>1</who><who_name>alice</who_name><award>15</award>' \
      '<when>2026-10-14T10:00:00Z</when></f>' \
      '<f><is_human>1</is_human><who>2</who><who_name>bob</who_name><award>10</award>' \
      '<when>2026-10-14T11:00:00Z</when></f></fb>',
      'today' => '2026-10-16T12:00:00Z'
    )
    { 'alice' => 2, 'bob' => 1 }.each do |name, count|
      link = xml.xpath("//tbody/tr[td[2][starts-with(normalize-space(.), '@#{name} (')]]/td[2]/a[@onclick]")
      assert_equal(1, link.size, xml)
      assert_equal(count, toggled_rows(xml, link.first).size, xml)
    end
  end

  def test_announces_the_state_of_the_award_details_when_the_link_is_toggled
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>1</who><who_name>jeff</who_name>' \
      '<award>10</award><when>2024-06-01T00:00:00Z</when></f></fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    link = xml.at_xpath('//tbody/tr/td[2]/a[@onclick]')
    assert_equal('false', link['aria-expanded'])
    script = <<~JS
      const attrs = { 'aria-expanded': #{link['aria-expanded'].to_json} };
      const link = {
        getAttribute: name => attrs[name],
        setAttribute: (name, value) => { attrs[name] = String(value); }
      };
      let visible = false;
      global.$ = () => ({ toggle() { visible = !visible; } });
      const click = Function(#{link['onclick'].to_json}).bind(link);
      for (let n = 0; n < 2; n++) {
        click();
        console.log(visible, attrs['aria-expanded']);
      }
    JS
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal(["true true\n", "false false\n"], out.lines)
  end

  def test_hides_the_payouts_row_behind_the_same_link
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>1</who><who_name>alice</who_name><award>20</award>' \
      '<when>2026-10-14T10:00:00Z</when></f>' \
      '<f><what>reconciliation</what><who>1</who><who_name>alice</who_name><when>2026-10-06T00:00:00Z</when>' \
      '<since>2026-08-01T00:00:00Z</since><awarded>100</awarded><balance>130</balance><payout>70</payout></f></fb>',
      'today' => '2026-10-16T12:00:00Z'
    )
    link = xml.xpath("//tbody/tr[td[2][starts-with(normalize-space(.), '@alice (')]]/td[2]/a[@onclick]").first
    rows = toggled_rows(xml, link)
    assert_equal(2, rows.size, xml)
    assert_includes(rows.map { |tr| tr.xpath('td[2]').text.strip }, 'Payouts:', xml)
    assert_equal(['display: none;'] * 2, rows.map { |tr| tr['style'] }, xml)
  end

  def test_a_settled_old_recipient_with_no_since_does_not_block_other_awards
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><who>7</who><who_name>alice</who_name><award>8</award><is_human>1</is_human>
            <when>2024-05-01T00:00:00Z</when></f>
          <f><who>7</who><what>reconciliation</what><awarded>0</awarded><balance>0</balance>
            <payout>0</payout><when>2024-05-02T00:00:00Z</when></f>
          <f><who>9</who><who_name>bob</who_name><award>5</award><is_human>1</is_human>
            <when>2024-06-01T00:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z'
    )
    assert_equal(['@bob'], xml.xpath('//tbody/tr/td[2]/span/a').map(&:text))
  end

  def test_renders_a_payout_without_since
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>1</who><who_name>jeff</who_name><award>60</award>' \
      '<when>2024-06-03T00:00:00Z</when></f>' \
      '<f><what>reconciliation</what><who>1</who><who_name>jeff</who_name><when>2024-05-31T00:00:00Z</when>' \
      '<awarded>100</awarded><payout>70</payout><balance>30</balance></f>' \
      '<f><what>reconciliation</what><who>1</who><who_name>jeff</who_name><when>2024-06-05T00:00:00Z</when>' \
      '<since>2024-05-31T00:00:00Z</since><awarded>100</awarded><payout>70</payout><balance>30</balance></f></fb>',
      'today' => '2024-06-10T00:00:00Z'
    )
    assert_includes(
      xml.xpath('//span/@title').map(&:to_s),
      "You've accumulated 100 points, a payout of 70 points has been made on 2024-05-31, " \
      'making the amount payable equal to 30',
      xml
    )
  end

  def test_keeps_the_sort_value_where_tablesorter_reads_it
    xml = xslt('<xsl:copy-of select="z:td-award(0)"/>', '<fb/>')
    assert_equal('0', xml.xpath('/td/@data-text').to_s, xml)
  end

  def test_orders_the_payouts_within_a_week_by_their_actual_instants
    payouts = [['2024-06-05T09:00:00Z', 20], ['2024-06-05T10:00:00+02:00', 10]].map do |stamp, amount|
      "<f><what>reconciliation</what><who>42</who><who_name>alice</who_name><when>#{stamp}</when>" \
        "<since>2024-05-20T00:00:00Z</since><awarded>40</awarded><payout>#{amount}</payout><balance>5</balance></f>"
    end.join
    award = '<f><who>42</who><who_name>alice</who_name><is_human>1</is_human>' \
            '<when>2024-06-03T12:00:00Z</when><award>4</award></f>'
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>", "<fb>#{award}#{payouts}</fb>",
      'today' => '2024-06-06T00:00:00Z'
    )
    row = xml.at_xpath('//tbody/tr[td[2][normalize-space(.)="Payouts:"]]')
    assert_equal(%w[10 20], row.xpath('td/span[@title]').map(&:text), xml)
  end

  def test_prints_since_dates_without_timezone
    [
      '<fb/>',
      '<fb><f><what>reconciliation</what><when>2024-07-03T00:00:00Z</when><since>2024-06-01T00:00:00Z</since>' \
      '<who>7</who><who_name>dude</who_name><awarded>100</awarded><payout>70</payout><balance>30</balance></f>' \
      '<f><is_human>1</is_human><who>7</who><who_name>dude</who_name><award>40</award>' \
      '<when>2024-07-02T00:00:00Z</when></f></fb>'
    ].each do |fb|
      xml = xslt("<r><xsl:apply-templates select='/' mode='awards'/></r>", fb, 'today' => '2024-07-05T00:00:00Z')
      assert_match(/(No awards since|Since) \d{4}-\d{2}-\d{2}[ (]/, xml.to_s, xml)
      refute_match(/\d{4}-\d{2}-\d{2}Z/, xml.to_s, xml)
    end
  end

  def test_separates_many_reasons
    xml = xslt(
      "<r><xsl:call-template name=\"programmer\">
        <xsl:with-param name=\"id\" select=\"'1'\"/>
        <xsl:with-param name=\"name\" select=\"'jeff'\"/>
      </xsl:call-template></r>",
      '
      <fb>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2024-10-08T10:00:00Z</when>
          <why><v>first reason</v><v>second reason</v></why>
        </f>
      </fb>
      ',
      'today' => '2024-10-14T12:00:00Z'
    )
    assert_equal(1, xml.xpath('//td[text()="first reason; second reason"]').size, xml)
  end

  def test_gives_a_row_to_a_programmer_owed_points_without_recent_awards
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>reconciliation</what>
          <when>2024-05-20T00:00:00Z</when>
          <since>2024-04-01T00:00:00Z</since>
          <who>7</who>
          <who_name>dude</who_name>
          <awarded>100</awarded>
          <payout>70</payout>
          <balance>30</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>7</who>
          <who_name>dude</who_name>
          <award>100</award>
          <when>2024-05-01T00:00:00Z</when>
        </f>
        <f>
          <is_human>1</is_human>
          <who>7</who>
          <who_name>dude</who_name>
          <award>45</award>
          <when>2024-05-25T00:00:00Z</when>
        </f>
        <f>
          <is_human>1</is_human>
          <who>8</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2024-07-02T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_includes(xml.xpath('//tbody/tr/td[last()]').map { |td| td.text.strip }, '75', xml)
  end

  def test_ignores_future_reconciliation_when_giving_a_row_to_a_programmer_owed_points
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>reconciliation</what>
          <when>2024-05-20T00:00:00Z</when>
          <since>2024-04-01T00:00:00Z</since>
          <who>7</who>
          <who_name>dude</who_name>
          <awarded>100</awarded>
          <payout>70</payout>
          <balance>30</balance>
        </f>
        <f>
          <what>reconciliation</what>
          <when>2024-08-01T00:00:00Z</when>
          <since>2024-07-31T00:00:00Z</since>
          <who>7</who>
          <who_name>dude</who_name>
          <awarded>0</awarded>
          <payout>75</payout>
          <balance>0</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>7</who>
          <who_name>dude</who_name>
          <award>100</award>
          <when>2024-05-01T00:00:00Z</when>
        </f>
        <f>
          <is_human>1</is_human>
          <who>7</who>
          <who_name>dude</who_name>
          <award>45</award>
          <when>2024-05-25T00:00:00Z</when>
        </f>
        <f>
          <is_human>1</is_human>
          <who>8</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2024-07-02T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_includes(xml.xpath('//tbody/tr/td[last()]').map { |td| td.text.strip }, '75', xml)
    assert_equal(1, xml.xpath("//tbody/tr[contains(., '@dude')]").size, xml)
  end

  def test_gives_no_row_to_a_programmer_with_only_a_future_reconciliation
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>reconciliation</what>
          <when>2024-08-01T00:00:00Z</when>
          <since>2024-04-01T00:00:00Z</since>
          <who>9</who>
          <who_name>later</who_name>
          <awarded>0</awarded>
          <payout>0</payout>
          <balance>50</balance>
        </f>
        <f>
          <is_human>1</is_human>
          <who>8</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>2024-07-02T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_empty(xml.xpath("//tbody/tr[contains(., '@later')]"), xml)
    assert_equal(1, xml.xpath("//tbody/tr[contains(., '@jeff')]").size, xml)
  end

  def test_renders_awards_header_with_five_digit_and_negative_years
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>future</who_name>
          <award>10</award>
          <when>10000-01-05T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '10000-01-06T12:00:00Z'
    )
    refute_empty(xml.xpath('//table[@id="awards"]//th[starts-with(text(), "w")]'), xml)
    assert_includes(xml.xpath('//table[@id="awards"]//th/@title').map(&:text).join(' '), '10000')
  end

  def test_renders_awards_header_with_negative_year
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>ancient</who_name>
          <award>10</award>
          <when>-0001-01-05T00:00:00Z</when>
        </f>
      </fb>
      ',
      'today' => '-0001-01-06T12:00:00Z'
    )
    refute_empty(xml.xpath('//table[@id="awards"]//th[starts-with(text(), "w")]'), xml)
    assert_includes(xml.xpath('//table[@id="awards"]//th/@title').map(&:text).join(' '), '-0001')
  end

  def test_retains_the_last_known_profile_when_a_named_award_leaves_the_running_window
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><who>42</who><where>github</where><is_human>1</is_human><award>8</award>
            <who_name>alice</who_name><when>2024-05-01T00:00:00Z</when></f>
          <f><who>42</who><where>github</where><is_human>1</is_human><award>3</award>
            <who_name>older</who_name><when>2024-04-01T00:00:00Z</when></f>
          <f><who>42</who><where>github</where><is_human>1</is_human><award>1</award>
            <who_name>retired</who_name><stale>who</stale><when>2024-05-03T00:00:00Z</when></f>
          <f><who>42</who><where>gitlab</where><is_human>1</is_human><award>1</award>
            <who_name>other</who_name><when>2024-05-02T00:00:00Z</when></f>
          <f><who>42</who><where>github</where><is_human>1</is_human><award>2</award>
            <who_name>future</who_name><when>2024-06-03T00:00:00Z</when></f>
          <f><who>42</who><where>github</where><is_human>1</is_human><award>5</award>
            <when>2024-06-01T00:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z'
    )
    row = xml.at_xpath('//tbody/tr[1]')
    assert_equal('@alice', row.at_xpath('td[2]/span').text.strip)
    assert_equal('https://github.com/alice', row.at_xpath('td[1]/a')['href'])
    assert_equal('1 award', row.at_xpath('td[2]/a').text)
    assert_equal('+5', row.at_xpath('td[last()]').text.strip)
    assert_equal('+5', xml.at_xpath('//tfoot/tr/td[last()]').text.strip)
  end

  def test_does_not_infer_a_github_profile_from_another_provider_or_an_ambiguous_history
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><where>gitlab</where><who>42</who><who_name>alice</who_name>
            <award>8</award><is_human>1</is_human><when>2024-05-01T00:00:00Z</when></f>
          <f><where>gitlab</where><who>42</who>
            <award>5</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>
          <f><where>github</where><who><v>42</v><v>99</v></who><who_name>bob</who_name>
            <award>8</award><is_human>1</is_human><when>2024-05-01T00:00:00Z</when></f>
          <f><where>github</where><who>4299</who>
            <award>4</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>
          <f><where>github</where><who>7</who><who_name><v>carol</v><v>dan</v></who_name>
            <award>8</award><is_human>1</is_human><when>2024-05-01T00:00:00Z</when></f>
          <f><where>github</where><who>7</who>
            <award>3</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>
          <f><where>github</where><who>812</who><who_name>eve</who_name>
            <award>8</award><is_human>1</is_human><when>2024-05-01T00:00:00Z</when></f>
          <f><where>github</where><who><v>8</v><v>12</v></who>
            <award>2</award><is_human>1</is_human><when>2024-06-01T00:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z'
    )
    rows = xml.xpath('//tbody/tr[td[@class="avatar"]]')
    assert_equal(4, rows.size)
    assert_empty(rows.xpath('td[@class="avatar"]/a | td[2]/span/a'))
  end

  def test_shows_the_account_id_when_an_award_has_no_known_login
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>42</who>' \
      '<award>10</award><when>2024-06-01T00:00:00Z</when></f></fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    row = xml.at_xpath('//tbody/tr[td[@class="avatar"]]')
    assert_equal('Account #42', row.at_xpath('./td[2]/span').text, xml)
    assert_empty(row.xpath('./td[1]//img | ./td[2]/span/a'), xml)
    assert_equal('1 award', row.at_xpath('./td[2]/a').text, xml)
  end

  def test_requests_small_github_avatars
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb><f><is_human>1</is_human><who>1</who><who_name>jeff</who_name>' \
      '<award>10</award><when>2024-06-01T00:00:00Z</when></f></fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    img = xml.xpath('//td[@class="avatar"]/a[@href="https://github.com/jeff"]/img').first
    assert_equal('https://github.com/jeff.png?size=64', img['src'], xml)
    assert_equal('@jeff', img['alt'], xml)
    assert_equal('lazy', img['loading'], xml)
  end

  def test_uses_only_logins_known_at_the_reporting_instant
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      <<~XML,
        <fb>
          <f><what>who-has-name</what><who>42</who><name>alice</name><when>2024-06-02T12:00:00+02:00</when></f>
          <f><what>who-has-name</what><who>42</who><name>later</name><when>2024-06-02T10:00:01Z</when></f>
          <f><who>42</who><award>9</award><is_human>1</is_human><when>2024-06-01T10:00:00Z</when></f>
          <f><who>99</who><who_name>bob</who_name><award>4</award><is_human>1</is_human>
            <when>2024-06-01T10:00:00Z</when></f>
          <f><what>reconciliation</what><who>99</who><who_name>future</who_name><when>2024-07-01T00:00:00Z</when>
            <since>2024-06-01T10:00:00Z</since><awarded>0</awarded><payout>0</payout><balance>0</balance></f>
        </fb>
      XML
      'today' => '2024-06-02T10:00:00Z'
    )
    links = xml.xpath('//td[@class="avatar"]/a')
    assert_equal(%w[https://github.com/alice https://github.com/bob], links.map { |link| link['href'] })
    assert_equal(%w[@alice @bob], links.map { |link| link.at_xpath('img')['alt'] })
  end

  def test_shows_the_newest_login_when_awards_are_stored_out_of_order
    facts = [%w[new-login 2024-06-01], %w[old-login 2024-05-30]].map do |login, date|
      "<f><who>42</who><who_name>#{login}</who_name><award>5</award>" \
        "<is_human>1</is_human><when>#{date}T00:00:00Z</when></f>"
    end.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>", "<fb>#{facts}</fb>",
      'today' => '2024-06-02T00:00:00Z'
    )
    link = xml.at_xpath('//table[@id="awards"]/tbody/tr/td/span/a')
    assert_equal('@new-login', link.text)
    assert_equal('https://github.com/new-login', link['href'])
  end

  def test_keeps_who_name_when_last_fact_in_group_lacks_it
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '<fb>' \
      '<f><is_human>1</is_human><who>42</who><who_name>alice</who_name>' \
      '<award>10</award><when>2024-05-30T00:00:00Z</when></f>' \
      '<f><is_human>1</is_human><who>42</who><who_name/>' \
      '<award>5</award><when>2024-06-01T00:00:00Z</when></f>' \
      '<f><is_human>1</is_human><who>42</who>' \
      '<award>3</award><when>2024-06-01T12:00:00Z</when></f>' \
      '</fb>',
      'today' => '2024-06-02T00:00:00Z'
    )
    img = xml.xpath('//td[@class="avatar"]/a[@href="https://github.com/alice"]/img').first
    refute_nil(img, xml)
    assert_equal('https://github.com/alice.png?size=64', img['src'], xml)
    assert_equal('@alice', img['alt'], xml)
    assert_equal('@alice', xml.at_xpath('//td//a[@href="https://github.com/alice" and text()="@alice"]').text, xml)
  end

  private

  def toggled_rows(xml, link)
    selector = link['onclick'][/\A\$\('(\.[\w-]+)'\)\.toggle\(\);/, 1]
    refute_nil(selector, xml)
    xml.css(selector)
  end
end
