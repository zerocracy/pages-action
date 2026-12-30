# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require_relative '../test__helper'

class TestRepositories < Minitest::Test
  def test_uses_one_stored_value_for_each_repository_field
    fields = {
      repository_name: %w[example/library example/archive], description: ['Primary library', 'Former name'],
      stars: [1, 17], forks: [2, 9], language: %w[Ruby Python], open_issues: [1, 8],
      updated_at: %w[2024-10-01T10:00:00Z 2024-10-05T22:00:00Z]
    }
    record = fields.map { |key, values| "<#{key}>#{values.map { |v| "<v>#{v}</v>" }.join}</#{key}>" }.join
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      "<fb><f><what>repo-details</what>#{record}</f></fb>"
    )
    row = xml.at_xpath('//li')
    assert_equal('https://github.com/example/library', row.at_xpath('a')['href'])
    expected = 'example/library Primary library [ 1 star · 2 forks · Ruby · 1 open issue or pull request · ' \
               'updated 2024-10-01 ]'
    assert_equal(expected, row.text.strip)
    assert_equal('2024-10-01T10:00:00Z', row.at_xpath('time')['datetime'])
  end

  def test_shows_only_available_figures_for_repositories
    facts =
      ['', '<stars>0</stars><open_issues>1</open_issues>'].each_with_index.map do |fields, i|
        "<f><what>repo-details</what><repository_name>org/repo#{i}</repository_name>#{fields}</f>"
      end
    xml = xslt("<r><xsl:apply-templates select='/' mode='repositories'/></r>", "<fb>#{facts.join}</fb>")
    expected = ['org/repo0', 'org/repo1 [ 0 stars · 1 open issue or pull request ]']
    assert_equal(expected, xml.xpath('//li').map { |item| item.text.strip })
  end

  def test_identifies_incomplete_repository_rows_without_linking_the_github_homepage
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      '<fb><f><what>repo-details</what><repository>42</repository><stars>0</stars></f>' \
      '<f><what>repo-details</what><repository_name> </repository_name><forks>2</forks></f>' \
      '<f><what>repo-details</what><repository_name>org/web</repository_name></f></fb>'
    )
    assert_equal(['https://github.com/org/web'], xml.xpath('//li/a/@href').map(&:text))
    rows = xml.xpath('//li').map { |row| row.text.strip }
    assert_includes(rows, 'Repository #42 [ 0 stars ]')
    assert_includes(rows, 'Unknown repository [ 2 forks ]')
    assert_includes(rows, 'org/web')
  end

  def test_labels_each_repository_count_with_its_own_value
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      '<fb><f><what>repo-details</what><repository_name>foo/bar</repository_name>' \
      '<stars>2</stars><forks>7</forks><open_issues>4</open_issues></f></fb>'
    )
    assert_equal('foo/bar [ 2 stars · 7 forks · 4 open issues and pull requests ]', xml.xpath('//li').text.strip)
  end

  def test_keeps_the_latest_cached_snapshot_of_a_renamed_repository
    previous = '<f><what>repo-details</what><repository>42</repository><repository_name>org/old</repository_name>' \
               '<stars>90</stars><_time>2024-06-04T09:00:00+02:00</_time></f>'
    current = '<f><what>repo-details</what><repository>42</repository><repository_name>org/new</repository_name>' \
              '<where>github</where><stars>6</stars><_time>2024-06-04T08:00:00Z</_time></f>'
    other = '<f><what>repo-details</what><repository>43</repository><repository_name>org/other</repository_name></f>'
    [previous + current, current + previous].each do |pair|
      xml = xslt("<r><xsl:apply-templates select='/' mode='repositories'/></r>", "<fb>#{pair}#{other}</fb>")
      assert_equal(%w[org/new org/other], xml.xpath('//li/a').map(&:text), xml)
      assert_equal('org/new [ 6 stars ]', xml.at_xpath('//li').text.strip)
    end
  end

  def test_scopes_cached_numbers_to_the_provider_and_orders_snapshots_without_a_capture_time
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      <<~XML
        <fb>
          <f><what>repo-details</what><repository>42</repository><repository_name>org/first</repository_name>
            <updated_at>2024-06-01T00:00:00Z</updated_at><_id>21</_id></f>
          <f><what>repo-details</what><repository>42</repository><repository_name>org/recent</repository_name>
            <updated_at>2024-06-03T00:00:00Z</updated_at><_id>12</_id></f>
          <f><what>repo-details</what><repository>42</repository><repository_name>org/second</repository_name>
            <updated_at>2024-06-03T00:00:00Z</updated_at><_id>8</_id></f>
          <f><what>repo-details</what><repository>42</repository><repository_name>mirror/project</repository_name>
            <where>gitlab</where><_time>2024-06-12T00:00:00Z</_time></f>
        </fb>
      XML
    )
    assert_equal(['org/recent'], xml.xpath('//li/a[starts-with(.,"org/")]').map(&:text))
  end

  def test_orders_cached_snapshots_by_the_first_displayed_update
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      <<~XML
        <fb>
          <f><what>repo-details</what><repository>42</repository><repository_name>org/old</repository_name>
            <updated_at>2024-06-01T00:00:00Z</updated_at></f>
          <f><what>repo-details</what><repository>42</repository><repository_name>org/new</repository_name>
            <updated_at><v>2024-06-03T00:00:00Z</v><v>2024-05-30T00:00:00Z</v></updated_at></f>
        </fb>
      XML
    )
    assert_equal(['org/new'], xml.xpath('//li/a').map(&:text))
    assert_equal('2024-06-03T00:00:00Z', xml.at_xpath('//li/time')['datetime'])
  end

  def test_sorts_and_links_repository_names_without_surrounding_whitespace
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      <<~XML
        <fb>
          <f><what>repo-details</what><repository_name><v> zeta/end </v><v>old/end</v></repository_name></f>
          <f><what>repo-details</what><repository_name>alpha/front&#10;</repository_name></f>
          <f><what>repo-details</what><repository_name>  </repository_name><repository>42</repository></f>
        </fb>
      XML
    )
    links = xml.xpath('//li/a')
    assert_equal(%w[https://github.com/alpha/front https://github.com/zeta/end], links.map { |a| a['href'] })
    assert_equal(%w[alpha/front zeta/end], links.map(&:text))
    assert_includes(xml.xpath('//li').map { |row| row.text.strip }, 'Repository #42')
  end

  def test_sorts_repositories_ignoring_case
    names = %w[yegor256/factbase zerocracy/Zerocracy.github.io zerocracy/baza Yegor256/Tacit]
    facts = names.map { |n| "<f><what>repo-details</what><repository_name>#{n}</repository_name></f>" }.join
    xml = xslt("<r><xsl:apply-templates select='/' mode='repositories'/></r>", "<fb>#{facts}</fb>")
    assert_equal(
      %w[yegor256/factbase Yegor256/Tacit zerocracy/baza zerocracy/Zerocracy.github.io],
      xml.xpath('//li/a').map(&:text),
      xml
    )
  end

  def test_prints_the_day_of_the_last_update
    time = updated('2024-09-20T10:00:00Z').xpath('//time').first
    assert_equal('2024-09-20', time.text, 'the date text is not the day of the update')
  end

  def test_titles_the_time_with_the_day_of_the_last_update
    time = updated('2024-09-20T10:00:00Z').xpath('//time').first
    assert_equal('2024-09-20', time['title'], 'the tooltip is not the day of the update')
  end

  def test_keeps_the_full_moment_in_the_datetime
    time = updated('2024-09-20T10:00:00Z').xpath('//time').first
    assert_equal('2024-09-20T10:00:00Z', time['datetime'], 'the datetime lost its time')
  end

  def test_ignores_unusable_repository_update_dates
    xml = xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      <<~XML
        <fb>
          <f><what>repo-details</what><repository_name>org/a</repository_name><updated_at>unknown</updated_at></f>
          <f><what>repo-details</what><repository_name>org/b</repository_name><stars>2</stars>
            <updated_at>2024-02-30T12:00:00Z</updated_at></f>
          <f><what>repo-details</what><repository_name>org/c</repository_name>
            <updated_at> 2024-02-29T12:30:00+05:30 </updated_at></f>
          <f><what>repo-details</what><repository_name>org/d</repository_name><updated_at>2024-09-20</updated_at></f>
        </fb>
      XML
    )
    rows = xml.xpath('//li')
    assert_equal(['org/a', 'org/b [ 2 stars ]'], rows.first(2).map { |row| row.text.strip })
    assert_equal(%w[2024-02-29T12:30:00+05:30 2024-09-20], xml.xpath('//time/@datetime').map(&:value))
    assert_equal(%w[2024-02-29 2024-09-20], xml.xpath('//time').map(&:text))
  end

  def test_exports_only_repository_dates_the_relative_time_script_can_parse
    valid = %w[2024-02-29 2024-02-29T12:30:00Z 2024-02-29T14:30:00+02:00 2024-02-29T07:30:00.123-05:00]
    invalid = %w[2024-02-29+02:00 2024-02-29Z 2024-02-29-05:00 2023-02-29 12345-02-28T10:00:00Z]
    facts =
      (valid + invalid).each_with_index.map do |stamp, index|
        "<f><what>repo-details</what><repository_name>org/r#{index}</repository_name>" \
          "<updated_at>#{stamp}</updated_at></f>"
      end
    xml = xslt("<r><xsl:apply-templates select='/' mode='repositories'/></r>", "<fb>#{facts.join}</fb>")
    stamps = xml.xpath('//time/@datetime').map(&:value)
    assert_equal(valid, stamps)
    script = 'process.stdout.write(process.argv.slice(1).filter(s => Number.isNaN(Date.parse(s))).join(","));'
    output, status = Open3.capture2('node', '-e', script, *stamps)
    assert_predicate(status, :success?)
    assert_empty(output)
  end

  def test_prints_no_time_without_an_update
    xml = updated('')
    assert_empty(xml.xpath('//time'), 'a time was printed for a repository without an update')
    refute_includes(xml.xpath('//li').text, 'updated', 'the word updated was printed without a date')
  end

  private

  def updated(stamp)
    xslt(
      "<r><xsl:apply-templates select='/' mode='repositories'/></r>",
      '<fb><f><what>repo-details</what><repository_name>foo/bar</repository_name>' \
      "<open_issues>1</open_issues><updated_at>#{stamp}</updated_at></f></fb>"
    )
  end
end
