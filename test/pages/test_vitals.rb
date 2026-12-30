# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'nokogiri'
require 'online'
require 'open3'
require 'w3c_validators'
require 'webmock/minitest'
require_relative '../test__helper'

class TestVitals < Minitest::Test
  def test_treats_blank_account_ids_like_missing_ids_in_the_awards_and_both_descriptions
    xml = xslt(
      '<xsl:apply-imports/>',
      <<~XML,
        <fb>
          <f><who/><who_name>alice</who_name><award>3</award><is_human>1</is_human><when>2024-09-21T00:00:00Z</when></f>
          <f><who> </who><who_name>bob</who_name><award>7</award><is_human>1</is_human><when>2024-09-21T00:00:00Z</when></f>
          <f><who_name>alice</who_name><award>4</award><is_human>1</is_human><when>2024-09-21T00:00:00Z</when></f>
          <f><who>42</who><who_name>alice</who_name><award>9</award>
            <is_human>1</is_human><when>2024-09-21T00:00:00Z</when></f>
          <f><what>reconciliation</what><who/><who_name>alice</who_name><when>2024-09-20T01:00:00Z</when>
            <since>2024-09-19T00:00:00Z</since><awarded>0</awarded><balance>5</balance><payout>1</payout></f>
        </fb>
      XML
      'today' => '2024-09-26T04:04:04Z', 'name' => 'test', 'logo' => 'x', 'url' => 'https://example.com',
      'version' => '0.0.1', 'latest-version' => '0.0.1', 'fbe' => '0.0.50', 'adless' => 'false',
      'css-links' => '', 'js-links' => '', 'css' => '', 'js' => ''
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]')
    values =
      rows.map do |row|
        [
          row.at_xpath('td[2]/span/a').text,
          row.at_xpath('td[last()-1]').text.strip,
          row.at_xpath('td[last()]').text.strip
        ]
      end
    assert_equal([%w[@alice +7 12], ['@alice', '+9', ''], ['@bob', '+7', '']], values.sort)
    %w[@name="description" @property="og:description"].each do |attr|
      assert_includes(xml.at_xpath("//meta[#{attr}]")['content'], '23 total points earned, 3 contributors.')
    end
  end

  def test_fn_pmp_matches_individual_policy_areas
    xml = xslt(
      '<r><xsl:value-of select="$days"/><xsl:apply-templates select="/" mode="awards"/></r>',
      <<~XML,
        <fb>
          <f><what>pmp</what><area><v>scope</v><v>hr</v></area><days_of_running_balance>7</days_of_running_balance></f>
          <f><what>pmp</what><area>hr</area><days_of_running_balance>14</days_of_running_balance></f>
          <f><who>7</who><is_human>1</is_human><when>2024-06-01T12:00:00Z</when><award>20</award></f>
        </fb>
      XML
      'today' => '2024-06-10T12:00:00Z'
    )
    assert_equal('7', xml.at_xpath('/r/text()').text.strip, xml)
    assert_includes(xml.at_xpath('/r/p').text, '7 days before today', xml)
    assert_empty(xml.xpath('//table[@id="awards"]'), xml)
  end

  def test_validate_html_via_w3c
    WebMock.enable_net_connect! do
      skip('not online') unless online?
      html = generate_vitals_html
      v = W3CValidators::NuValidator.new.validate_text(html)
      errors = v.errors.map { |e| "  Line #{e.line}: #{e.message.strip}" }.join("\n")
      assert_empty(v.errors, "W3C validation errors:\n#{errors}\n\nHTML:\n#{html}")
    rescue Net::HTTPRetriableError => e
      raise unless e.response.is_a?(Net::HTTPTemporaryRedirect) &&
                   e.response['location'].to_s.start_with?('https://status.w3.org/incidents/')
      jar = File.expand_path('../../node_modules/vnu-jar/build/dist/vnu.jar', __dir__)
      output, status = Open3.capture2e('java', '-Xss4m', '-jar', jar, '--errors-only', '-', stdin_data: html)
      assert_predicate(status, :success?, output)
    rescue Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ETIMEDOUT,
      SocketError, Net::OpenTimeout, Net::ReadTimeout,
      W3CValidators::ValidatorUnavailable, W3CValidators::ParsingError,
      OpenSSL::SSL::SSLError
      skip('W3C validator unavailable')
    end
  end

  def test_skipping_the_validator_preserves_the_network_policy_for_the_next_test
    WebMock.disable_net_connect!(allow_localhost: true) do
      validation = self.class.new('test_validate_html_via_w3c')
      validation.define_singleton_method(:online?) { false }
      assert_predicate(validation.run, :skipped?)
      refute(WebMock.net_connect_allowed?('https://api.github.com'))
      assert(WebMock.net_connect_allowed?('http://localhost'))
    end
  end

  def test_fn_index
    {
      3.3 => ['darkgreen', '3.30'],
      1 => ['darkgreen', '1.00'],
      0.2 => ['darkred', '0.20'],
      0 => ['darkred', '0.00'],
      0.996 => ['darkgreen', '1.00']
    }.each do |k, v|
      xml = xslt("<xsl:copy-of select='z:index(#{k})'/>", '<fb/>')
      assert_equal(v[0], xml.xpath('/span/@class').to_s, xml)
      assert_equal(v[1], xml.xpath('/span/text()').to_s, xml)
    end
  end

  def test_validates_locally_when_w3c_redirects_to_an_incident
    incident = 'https://status.w3.org/incidents/example'
    validate_redirect(incident, '<!doctype html><html lang="en"><title>Vitals</title><p>Report</p></html>')
    error =
      assert_raises(Minitest::Assertion) do
        validate_redirect(incident, '<!doctype html><html lang="en"><p>Missing title</p></html>')
      end
    assert_match(/title/, error.message)
  end

  def test_propagates_unrelated_validator_redirects
    assert_raises(Net::HTTPRetriableError) { validate_redirect('https://example.org/other', '<p>Report</p>') }
  end

  def test_renders_a_fact_that_has_two_moments
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='awards'/></r>",
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>7</days_of_running_balance>
        </f>
        <f>
          <what>something</what>
          <who>5</who>
        </f>
        <f>
          <is_human>1</is_human>
          <who>1</who>
          <who_name>jeff</who_name>
          <award>10</award>
          <when>
            <v t="T">2024-07-02T00:00:00Z</v>
            <v t="T">2024-07-03T00:00:00Z</v>
          </when>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_equal(1, xml.xpath('//tbody/tr[not(@class)]').size, xml)
  end

  def test_fn_pmp
    xml = xslt(
      '<r><xsl:value-of select="z:pmp(\'hr\', \'foo\', \'bar\')"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>foo</area>
          <xyz>test</xyz>
        </f>
      </fb>
      '
    )
    assert_equal('bar', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_pmp_reads_one_of_many_values
    xml = xslt(
      '<r><xsl:value-of select="z:pmp(\'hr\', \'days\', \'28\')"/></r>',
      "<fb><f><what>pmp</what><area>hr</area><days>\n  <v>56</v>\n  <v>14</v>\n</days></f></fb>"
    )
    assert_equal('56', xml.xpath('/r/text()').to_s, xml)
  end

  def test_offers_badge_markdown_as_a_named_button
    doc = Nokogiri::HTML(generate_vitals_html)
    button = doc.at_css('footer button.copy[type="button"]')
    refute_nil(button, 'The clipboard action must be a button in the footer')
    assert_equal('Copy badge Markdown', button.text.strip)
    markdown = '[![discipline](https://example.com/test-badge.svg)](https://example.com/test-vitals.html)'
    assert_equal(markdown, button['data-text'])
  end

  def test_links_only_published_reports_to_their_canonical_url
    { 'https://example.org/reports' => ['https://example.org/reports/test-vitals.html'], '' => [] }.each do |url, links|
      doc = xslt(
        '<xsl:apply-imports/>', '<fb/>',
        'today' => '2026-11-12T00:00:00Z', 'name' => 'test', 'logo' => '', 'url' => url,
        'version' => '0.0.1', 'latest-version' => '0.0.1', 'fbe' => '0.0.50', 'adless' => 'false',
        'css-links' => '', 'js-links' => '', 'css' => '', 'js' => ''
      )
      assert_equal(links, doc.xpath('/html/head/link[@rel="canonical"]/@href').map(&:value), doc.to_xml)
    end
  end

  def test_dot_shows_the_latest_fact_of_the_week
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>7</days_of_running_balance>
        </f>
        <f>
          <what>dimensions-of-terrain</what>
          <when>2024-07-04T00:00:00Z</when>
          <total_repositories>99</total_repositories>
        </f>
        <f>
          <what>dimensions-of-terrain</what>
          <when>2024-07-02T00:00:00Z</when>
          <total_repositories>3</total_repositories>
        </f>
      </fb>
      ',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_equal('99', xml.xpath('//td[@class="ff right"]/text()').to_s.strip, xml)
  end

  def test_dot_shows_a_dimension_missing_from_the_latest_fact_of_the_week
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2024-07-02T00:00:00Z</when>' \
      '<total_stars>140</total_stars><total_files>2370</total_files></f>' \
      '<f><what>dimensions-of-terrain</what><when>2024-07-04T00:00:00Z</when><total_files>2380</total_files></f></fb>',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_includes(xml.xpath('//tr[td[1]="total_stars"]/td[@class="ff right"]').map { |td| td.text.strip }, '140', xml)
  end

  def test_dot_prints_week_numbers_and_mondays_across_new_year
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2026-01-06T00:00:00Z</when>' \
      '<total_stars>7</total_stars></f></fb>',
      'today' => '2026-01-08T12:00:00Z'
    )
    th = xml.xpath('//th[@class="right"]')
    assert_equal(%w[w51 w52 w1 w2], th.map { |h| h.text.strip }, xml)
    assert_equal(
      [
        'Week #51 in 2025, starting on Monday 2025-12-15',
        'Week #52 in 2025, starting on Monday 2025-12-22',
        'Week #1 in 2026, starting on Monday 2025-12-29',
        'Week #2 in 2026, starting on Monday 2026-01-05'
      ],
      th.map { |h| h['title'] },
      xml
    )
  end

  def test_dot_shows_one_of_many_values
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2024-07-02T00:00:00Z</when>' \
      '<total_stars><v>10</v><v>12</v></total_stars></f></fb>',
      'today' => '2024-07-05T00:00:00Z'
    )
    assert_equal('10', xml.xpath('//td[@class="ff right"]/text()').to_s.strip, xml)
  end

  def test_fn_pmp_reads_one_fact
    xml = xslt(
      '<r><xsl:value-of select="z:pmp(\'hr\', \'days_of_running_balance\', \'28\')"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>28</days_of_running_balance>
        </f>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>56</days_of_running_balance>
        </f>
      </fb>
      '
    )
    assert_equal('28', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_pmp_reads_a_later_fact_with_the_property
    xml = xslt(
      '<r><xsl:value-of select="z:pmp(\'hr\', \'days_of_running_balance\', \'28\')"/></r>',
      '
      <fb>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <foo>1</foo>
        </f>
        <f>
          <what>pmp</what>
          <area>hr</area>
          <days_of_running_balance>56</days_of_running_balance>
        </f>
      </fb>
      '
    )
    assert_equal('56', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_format_signed
    {
      3.3 => ['0.0', '+3.3'],
      0 => ['0.0', '+0.0'],
      -1 => ['0.0', '-1.0'],
      5.123 => ['0.0', '+5.1'],
      -2.456 => ['0.0', '-2.5'],
      1.25 => ['0.0', '+1.3'],
      -1.25 => ['0.0', '-1.3'],
      -0.0333 => ['0.0', '0.0'],
      0.0 => ['0.0', '+0.0'],
      10.5 => ['0.00', '+10.50'],
      -7.8 => ['0.00', '-7.80'],
      10.6 => ['0.00', '+10.60'],
      1.005 => ['0.00', '+1.01'],
      0.145 => ['0.00', '+0.15'],
      -1.005 => ['0.00', '-1.01'],
      -0.145 => ['0.00', '-0.15'],
      1.0049 => ['0.00', '+1.00'],
      -1.0049 => ['0.00', '-1.00'],
      1.0051 => ['0.00', '+1.01'],
      -1.0051 => ['0.00', '-1.01'],
      1_000_000.065 => ['0.00', '+1000000.07'],
      -1_000_000.065 => ['0.00', '-1000000.07'],
      1.0e-7 => ['0.00', '+0.00'],
      -1.0e-7 => ['0.00', '0.00'],
      1.0e20 => ['0.00', '+100000000000000000000.00'],
      0.14499999999999996 => ['0.00', '+0.14'],
      1.0049999999999997 => ['0.00', '+1.00']
    }.each do |value, (format, expected)|
      xml = xslt("<r><xsl:value-of select=\"z:format-signed(#{value}, '#{format}')\"/></r>", '<fb/>')
      assert_equal(expected, xml.xpath('/r/text()').to_s, "Failed for value #{value} with format #{format}: #{xml}")
    end
  end

  def test_fn_rounded_preserves_nonfinite_values
    %w[NaN INF -INF].each do |value|
      xml = xslt("<r><xsl:value-of select=\"z:rounded(xs:double('#{value}'), 100)\"/></r>", '<fb/>')
      assert_equal(value, xml.xpath('/r/text()').to_s, xml)
    end
    xml = xslt('<r><xsl:value-of select="z:rounded(1, 0)"/></r>', '<fb/>')
    assert_equal('NaN', xml.xpath('/r/text()').to_s, xml)
  end

  def test_fn_format_signed_invalid_formats
    ['0', '0.000', '0.0000', 'invalid'].each do |invalid_format|
      assert_raises(StandardError) do
        xslt("<r><xsl:value-of select=\"z:format-signed(1.0, '#{invalid_format}')\"/></r>", '<fb/>')
      end
    end
  end

  def test_bylaws_responsive_columns_in_css
    f = File.join(__dir__, '../../target/css/main.css')
    skip("File not found:  #{f}") unless File.exist?(f)
    css = File.read(f).gsub(/\s+/, ' ').gsub(/\s*([{}:;()])\s*/, '\\1')
    assert_includes(css, '.bylaws .columns{column-count:5}', 'Desktop layout broken')
    assert_includes(css, '@media(max-width:1280px){.bylaws .columns{column-count:2}}', 'Tablet layout broken')
    assert_includes(css, '@media(max-width:768px){.bylaws .columns{column-count:1}}', 'Phone layout broken')
  end

  def test_preserves_the_proportions_of_a_wide_custom_logo_in_the_header
    f = File.join(__dir__, '../../target/css/main.css')
    skip("File not found:  #{f}") unless File.exist?(f)
    rules = File.read(f)[/header\s+img\s*\{([^}]+)\}/, 1]
    refute_nil(rules, 'Missing styles for the header logo')
    assert_match(/(?:\A|;)\s*object-fit:\s*contain\s*(?:;|\z)/, rules)
  end

  def test_moves_the_project_name_away_only_from_the_logo
    f = File.join(__dir__, '../../target/css/main.css')
    skip("File not found:  #{f}") unless File.exist?(f)
    css = File.read(f)
    assert_match(/header\s+img\s*\+\s*h1\s*\{[^}]*margin-left:\s*1em/, css)
    refute_match(/header\s+span\s*\{/, css, css)
    rule = css[/header\s+h1\s*\{([^}]*)\}/, 1].to_s.split(';').map { |d| d.gsub(/\s*:\s*/, ':').strip }
    refute(rule.any? { |d| d.start_with?('margin-left') }, css)
    assert_includes(rule, 'border-radius:.2em', css)
    assert_includes(rule, 'display:inline', css)
    assert_includes(rule, 'font-size:2em', css)
    assert_includes(rule, 'font-weight:bolder', css)
    assert_includes(rule, 'padding:0 .2em', css)
    assert_includes(rule, 'vertical-align:middle', css)
  end

  def test_prints_the_project_name_as_the_only_h1
    html = Nokogiri::HTML(generate_vitals_html)
    assert_equal(1, html.xpath('//h1').size, html.to_s)
    assert_equal('test', html.xpath('//header/h1').text.strip, html.to_s)
    assert_empty(html.xpath('//p/h1'), html.to_s)
    assert_equal('similar report', html.xpath('//header/h1/following-sibling::p/a').text, html.to_s)
  end

  def test_renders_the_heading_without_a_logo
    html = Nokogiri::HTML(generate_vitals_html(logo: ''))
    assert_equal('test', html.xpath('//header/h1').text.strip, html.to_s)
    assert_empty(html.xpath('//header/img'), html.to_s)
  end

  def test_css_links_allow_pipe_in_url
    xml = xslt(
      <<~XSL,
        <r>
          <xsl:call-template name="css-links">
            <xsl:with-param name="links" select="'https://cdn.example.com/app.css?next=a|b|abc123'"/>
          </xsl:call-template>
        </r>
      XSL
      '<fb/>'
    )
    link = xml.xpath('/r/link').first
    refute_nil(link, xml)
    assert_equal('https://cdn.example.com/app.css?next=a|b', link['href'])
    assert_equal('sha384-abc123', link['integrity'])
  end

  def test_js_links_keep_only_lines_with_a_hash
    xml = xslt(
      <<~XSL,
        <r>
          <xsl:call-template name="js-links">
            <xsl:with-param name="links"
              select="'https://cdn.example.com/a.js|abc&#10;https://cdn.example.com/b.js&#10;&#10;https://cdn.example.com/c.js|'"/>
          </xsl:call-template>
        </r>
      XSL
      '<fb/>'
    )
    scripts = xml.xpath('/r/script')
    assert_equal(1, scripts.size, xml)
    assert_equal('https://cdn.example.com/a.js', scripts.first['src'], xml)
    assert_equal('sha384-abc', scripts.first['integrity'], xml)
  end

  def test_css_links_skip_a_line_without_a_hash
    xml = xslt(
      <<~XSL,
        <r>
          <xsl:call-template name="css-links">
            <xsl:with-param name="links" select="'https://cdn.example.com/app.css'"/>
          </xsl:call-template>
        </r>
      XSL
      '<fb/>'
    )
    assert_empty(xml.xpath('/r/link'), xml)
  end

  def test_page_loads_the_scripts_given_in_js_links
    xml = xslt(
      '<xsl:apply-imports/>',
      '<fb/>',
      'today' => '2024-09-26T04:04:04Z', 'css' => '', 'js' => '', 'name' => 'test', 'logo' => 'x',
      'url' => 'https://example.com', 'version' => '0.0.1', 'latest-version' => '0.0.1', 'fbe' => '0.0.50',
      'adless' => 'false', 'css-links' => '', 'js-links' => 'https://cdn.example.com/jquery.js|xyz'
    )
    assert_equal(
      1, xml.xpath("//head/script[@src='https://cdn.example.com/jquery.js' and @integrity='sha384-xyz']").size, xml
    )
  end

  def test_adless_page_does_not_name_zerocracy_in_its_description
    html = generate_vitals_html(adless: 'true')
    refute_match(/zerocracy/i, html[%r{<meta name="description".*?/>}m].to_s, html)
  end

  def test_renders_the_body_as_html_with_an_empty_embedded_stylesheet
    ['', 'body { color: green; }'].each do |css|
      xml = xslt(
        '<xsl:apply-imports/>', '<fb/>',
        'today' => '2024-09-26T04:04:04Z', 'name' => 'Sample project', 'logo' => '', 'url' => '',
        'version' => '0.7.0', 'latest-version' => '0.7.0', 'fbe' => '1', 'adless' => 'true',
        'css-links' => '', 'js-links' => '', 'css' => css, 'js' => ''
      )
      page = Nokogiri::HTML5(xml.to_xml)
      header = page.at_css('body header')
      refute_nil(header, "The body disappeared with CSS #{css.inspect}")
      assert_includes(header.text, 'Sample project')
      assert_equal(css.empty? ? [] : [css], page.css('head > style').map(&:text))
    end
  end

  def test_does_not_combine_unidentified_recipients_by_trimming_empty_values
    xml = xslt(
      <<~XSL,
        <r missing="{z:same-login((), '')}" blank="{z:same-login('  ', '')}"
           internal="{z:same-login('a  b', 'a b')}"/>
      XSL
      '<fb/>'
    )
    %w[missing blank internal].each { |name| assert_equal('false', xml.root[name], name) }
  end

  def test_counts_the_contributors_in_the_description_by_who
    {
      '<who>1</who></f><f><when>2024-09-01T00:00:00Z</when><award>5</award><who>2</who>' => '2 contributors',
      '<who>1</who><who_name>old</who_name></f><f><when>2024-09-01T00:00:00Z</when><award>5</award><who>1</who>' \
      '<who_name>new</who_name>' => '1 contributor'
    }.each do |tail, people|
      xml = xslt(
        '<xsl:apply-imports/>',
        "<fb><f><when>2024-09-01T00:00:00Z</when><award>10</award>#{tail}</f></fb>",
        'today' => '2024-09-26T04:04:04Z', 'name' => 'test', 'logo' => 'x', 'url' => 'https://example.com',
        'version' => '0.0.1', 'latest-version' => '0.0.1', 'fbe' => '0.0.50', 'adless' => 'false',
        'css-links' => '', 'js-links' => '', 'css' => '', 'js' => ''
      )
      assert_includes(
        xml.xpath('//meta[@name="description"]/@content').to_s, ", #{people}.",
        "The awards of #{tail} must be counted as #{people}"
      )
    end
  end

  def test_combines_padded_login_only_awards_in_both_the_recipient_row_and_pay
    xml = xslt(
      '<xsl:apply-imports/>',
      <<~XML,
        <fb>
          <f><who_name>  Alice&#x9;</who_name><award>6</award><is_human>1</is_human>
            <when>2024-06-01T08:00:00Z</when></f>
          <f><who_name>alice</who_name><award>5</award><is_human>1</is_human>
            <when>2024-06-01T09:00:00Z</when></f>
          <f><what>reconciliation</what><who_name>ALICE </who_name>
            <when>2024-06-01T07:00:00Z</when><since>2024-05-31T00:00:00Z</since>
            <awarded>0</awarded><payout>0</payout><balance>4</balance></f>
          <f><who>42</who><who_name> alice </who_name><award>2</award><is_human>1</is_human>
            <when>2024-06-01T10:00:00Z</when></f>
        </fb>
      XML
      'today' => '2024-06-02T00:00:00Z', 'name' => 'demo', 'logo' => '', 'url' => '',
      'version' => '0.7.0', 'latest-version' => '0.7.0', 'fbe' => '1', 'adless' => 'true',
      'css-links' => '', 'js-links' => '', 'css' => '', 'js' => ''
    )
    rows = xml.xpath('//table[@id="awards"]/tbody/tr[td[@class="avatar"]]')
    assert_equal(2, rows.size)
    assert_equal(%w[+11 +2], rows.xpath('td[last()-1]').map { |cell| cell.text.strip })
    assert_equal(['15', ''], rows.xpath('td[last()]').map { |cell| cell.text.strip })
    assert_equal('2 awards', rows.first.at_xpath('td[2]/a').text)
    assert_equal('https://github.com/Alice', rows.first.at_xpath('td[1]/a')['href'])
    assert_equal('@alice', rows.last.at_xpath('td[2]/span/a').text)
    %w[@name="description" @property="og:description"].each do |attr|
      assert_includes(xml.at_xpath("//meta[#{attr}]")['content'], '13 total points earned, 2 contributors.')
    end
  end

  def test_counts_awards_without_an_id_by_login_in_the_page_descriptions
    facts = [['', 'Shared-Login'], ['', 'shared-login'], ['<who>42</who>', 'shared-login']].map do |id, login|
      "<f>#{id}<who_name>#{login}</who_name><is_human>1</is_human>" \
        '<when>2024-09-01T00:00:00Z</when><award>5</award></f>'
    end.join
    xml = xslt(
      '<xsl:apply-imports/>', "<fb>#{facts}</fb>",
      'today' => '2024-09-26T04:04:04Z', 'name' => 'test', 'logo' => 'x', 'url' => 'https://example.com',
      'version' => '0.0.1', 'latest-version' => '0.0.1', 'fbe' => '0.0.50', 'adless' => 'false',
      'css-links' => '', 'js-links' => '', 'css' => '', 'js' => ''
    )
    assert_equal(2, xml.xpath('//table[@id="awards"]/tbody/tr[not(contains(@class, "sub"))]').size, xml)
    %w[@name="description" @property="og:description"].each do |attr|
      assert_includes(xml.at_xpath("//meta[#{attr}]")['content'], '15 total points earned, 2 contributors.')
    end
  end

  def test_uses_only_the_supplied_logo_for_an_adless_social_preview
    doc = Nokogiri::HTML(generate_vitals_html(adless: 'true', logo: 'https://example.org/team.svg'))
    assert_equal(['https://example.org/team.svg'], doc.xpath('//head/meta[@property="og:image"]/@content').map(&:value))
    assert_empty(doc.xpath('//head/meta[starts-with(@property, "og:image:")]'))
  end

  def test_exposes_the_page_header_main_report_and_footer_as_landmarks
    doc = Nokogiri::HTML(generate_vitals_html)
    assert_equal(1, doc.css('[role="main"]').size)
    assert_equal(%w[header article footer], doc.css('body > div > *').map(&:name))
    assert(doc.at_css('[role="main"] h2'), 'the report sections must be in the main landmark')
  end

  def test_omits_the_social_preview_when_an_adless_page_has_no_logo
    doc = Nokogiri::HTML(generate_vitals_html(adless: 'true', logo: ''))
    assert_empty(doc.xpath('//head/meta[starts-with(@property, "og:image")]'))
  end

  def test_uses_the_supplied_logo_as_the_favicon
    assert_match(/<link rel="icon"\s+href="x"/, generate_vitals_html(adless: 'true'))
  end

  def test_omits_the_logo_and_the_favicon_when_the_logo_is_empty
    params = {
      'today' => '2024-09-26T04:04:04Z', 'name' => 'test', 'url' => 'https://example.com', 'version' => '0.0.1',
      'latest-version' => '0.0.1', 'fbe' => '0.0.50', 'css-links' => '', 'js-links' => '', 'css' => 'body{}',
      'js' => '', 'adless' => 'true'
    }
    empty = xslt('<xsl:apply-imports/>', '<fb/>', params.merge('logo' => ''))
    assert_empty(empty.xpath("//img[@alt='logo'] | //link[@rel='icon']"), empty)
    given = xslt('<xsl:apply-imports/>', '<fb/>', params.merge('logo' => 'x'))
    assert_equal(['x'], given.xpath("//img[@alt='logo']/@src").map(&:value), given)
    assert_equal(['x'], given.xpath("//link[@rel='icon']/@href").map(&:value), given)
  end

  def test_does_not_declare_a_non_svg_logo_as_svg
    html = generate_vitals_html
    refute_match(%r{<link rel="icon"[^>]*type="image/svg\+xml"}, html, html[/<link rel="icon"[^>]*>/])
  end

  def test_names_zerocracy_unless_adless_is_true
    ['', 'False', 'no'].each do |adless|
      assert_includes(generate_vitals_html(adless:), 'supervised by Zerocracy', "adless=#{adless.inspect}")
    end
  end

  def test_exposes_the_discipline_average_when_the_badge_image_cannot_be_seen
    { 14 => '+14.0', -0.02 => '+0.0', 1200 => '+999.0' }.each do |award, shown|
      page = Nokogiri::HTML(generate_vitals_html(award:))
      badge = page.at_css('img[src="test-badge.svg"]')
      assert_equal("Discipline: #{shown} average points per task", badge['alt'])
    end
  end

  def test_counts_one_contributor_in_its_description
    assert_match(/ 1 contributor\./, generate_vitals_html[%r{<meta name="description".*?/>}m].to_s)
  end

  def test_adless_page_carries_no_update_banner
    html = generate_vitals_html(adless: 'true')
    refute_match(%r{github\.com/zerocracy/pages-action/releases}, html, html)
    assert_match(%r{github\.com/zerocracy/pages-action/releases}, generate_vitals_html)
  end

  def test_carries_no_update_banner_without_the_latest_version
    html = generate_vitals_html(latest: '')
    refute_match(%r{github\.com/zerocracy/pages-action/releases}, html, html)
  end

  def test_links_only_published_versions_in_the_update_banner
    releases = 'https://github.com/zerocracy/pages-action/releases/tag/'
    local = Nokogiri::HTML(generate_vitals_html(version: '0.0.0')).at_css('footer p.red')
    assert_includes(local.text, '0.0.0')
    assert_equal(["#{releases}0.0.2"], local.css('a').map { |link| link['href'] })
    published = Nokogiri::HTML(generate_vitals_html).at_css('footer p.red')
    assert_equal(%w[0.0.1 0.0.2].map { |tag| "#{releases}#{tag}" }, published.css('a').map { |link| link['href'] })
  end

  def test_shows_the_size_of_the_factbase_rounded_in_its_units
    {
      10_000_001 => '10MB', 25_600_000 => '26MB', 10_001 => '10kB', 12_499 => '12kB', 10_000 => '10000 bytes'
    }.each do |size, text|
      html = generate_vitals_html(bytes: size)
      assert_includes(html, "#{text}</span>", "#{size} bytes must be shown as #{text}")
      assert_includes(html, "title=\"#{size} bytes\"", 'The tooltip must use the supplied byte size')
    end
  end

  def test_does_not_interpret_the_xml_fact_count_as_bytes_without_a_size_parameter
    html = generate_vitals_html
    assert_includes(html, '3 facts, version')
    refute_match(/title="\d+ bytes"/, html)
    refute_includes(html, "(they're big)")
  end

  def test_uses_the_byte_size_for_the_large_file_note
    refute_includes(generate_vitals_html(bytes: 1_000_000), "(they're big)")
    assert_includes(generate_vitals_html(bytes: 1_000_001), "(they're big)")
  end

  def test_says_there_is_no_dot_information_without_dimensions
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '<fb><f><what>dimensions-of-terrain</what><when>2024-10-13T12:30:55Z</when><_id>1</_id><_job>1</_job></f></fb>',
      'today' => '2024-10-14T12:00:00Z'
    )
    assert_empty(xml.xpath('//table'), xml)
    assert_includes(xml.xpath('//p').text, 'There is no information about the dimensions of terrain.', xml)
  end

  def test_renders_dot_with_five_digit_and_negative_years
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '
      <fb size="1" version="0.0.0">
        <f>
          <what>dimensions-of-terrain</what>
          <when>10000-01-05T00:00:00Z</when>
          <total_issues>1</total_issues>
        </f>
      </fb>
      ',
      'today' => '10000-01-06T12:00:00Z'
    )
    refute_empty(xml.xpath('//table//th[starts-with(text(), "w")]'), xml)
    assert_includes(xml.xpath('//table//th/@title').map(&:text).join(' '), '10000')
  end

  def test_renders_dot_with_negative_year
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='dot'/></r>",
      '
      <fb size="1" version="0.0.0">
        <f>
          <what>dimensions-of-terrain</what>
          <when>-0001-01-05T00:00:00Z</when>
          <total_issues>1</total_issues>
        </f>
      </fb>
      ',
      'today' => '-0001-01-06T12:00:00Z'
    )
    refute_empty(xml.xpath('//table//th[starts-with(text(), "w")]'), xml)
    assert_includes(xml.xpath('//table//th/@title').map(&:text).join(' '), '-0001')
  end

  def test_wraps_the_assessment_in_css
    f = File.join(__dir__, '../../target/css/main.css')
    skip("File not found:  #{f}") unless File.exist?(f)
    assert_includes(File.read(f).gsub(/\s+/, ''), '.assessmentpre{white-space:pre-wrap}')
  end

  def test_long_project_and_repository_names_can_wrap
    path = File.join(__dir__, '../../target/css/main.css')
    skip("File not found:  #{path}") unless File.exist?(path)
    rules = File.read(path).scan(/([^{}]+)\{[^{}]*overflow-wrap:\s*anywhere\b[^{}]*\}/)
    selectors = rules.flatten.flat_map { |rule| rule.split(',').map(&:strip) }
    assert_includes(selectors, 'header')
    assert_includes(selectors, '.repositories')
  end

  private

  def validate_redirect(location, html)
    WebMock.disable_net_connect! do
      stub_request(:post, /#{Regexp.escape(W3CValidators::NuValidator::MARKUP_VALIDATOR_URI)}/o)
        .to_return(status: 307, headers: { 'Location' => location })
      validation = self.class.new('test_validate_html_via_w3c')
      validation.define_singleton_method(:online?) { true }
      validation.define_singleton_method(:generate_vitals_html) { html }
      validation.test_validate_html_via_w3c
    end
  end

  def generate_vitals_html(adless: 'false', bytes: nil, latest: '0.0.2', logo: 'x', award: 14, version: '0.0.1')
    saxon = File.join(__dir__, '../../target/saxon.jar')
    skip("Saxon not built at #{saxon}") unless File.exist?(saxon)
    Dir.mktmpdir do |dir|
      input = File.join(dir, 'input.xml')
      File.write(input, <<~XML)
        <?xml version="1.0" encoding="UTF-8"?>
        <fb size="3">
          <f>
            <when>2024-07-03T22:22:22Z</when>
            <what>quality-of-service</what>
            <n_composite>0.5</n_composite>
          </f>
          <f>
            <when>2024-07-01T22:22:22Z</when>
            <award>#{award}</award>
            <who>526301</who>
            <where>github</where>
            <who_name>yegor256</who_name>
            <is_human>1</is_human>
            <why>test</why>
            <repository>777</repository>
          </f>
          <f>
            <who>526301</who>
            <what>who-has-name</what>
            <name>yegor256</name>
            <where>github</where>
            <when>2024-06-26T22:22:22Z</when>
          </f>
        </fb>
      XML
      output = File.join(dir, 'vitals.html')
      qbash(
        [
          "java -cp #{Shellwords.escape(File.join(File.dirname(saxon), '*'))} net.sf.saxon.Transform",
          "-s:#{Shellwords.escape(input)}",
          "-xsl:#{Shellwords.escape(File.join(__dir__, '../../xsl/vitals.xsl'))}",
          "-o:#{Shellwords.escape(output)}"
        ] + %w[
          today=2024-09-26T04:04:04Z
          name=test
          palette=classic
          url=https://example.com
          fbe=0.0.50
          css-links=
          js-links=
          css=body{}
          js=
        ].push("adless=#{adless}", "latest-version=#{latest}", "logo=#{logo}", "version=#{version}")
          .concat(bytes.nil? ? [] : ["factbase-bytes=#{bytes}"]).map { |p| Shellwords.escape(p) },
        stdout: fake_loog
      )
      File.read(output)
    end
  end
end
