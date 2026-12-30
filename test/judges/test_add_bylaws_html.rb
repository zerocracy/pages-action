# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/rules'
require 'factbase/tallied'
require_relative '../test__helper'

class TestAddBylawsHtml < Minitest::Test
  def test_publishing_the_same_bylaws_twice_performs_no_factbase_writes
    fb = Factbase.new
    with_formula(fb)
    load_it('add-bylaws-html', fb)
    unchanged = Factbase::Tallied.new(fb)
    load_it('add-bylaws-html', unchanged)
    assert_predicate(unchanged.churn, :zero?, unchanged.churn.to_s)
    fb.insert.what = 'bylaws'
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb))
    assert_includes(html(fb), '<strong>10</strong>')
  end

  def test_restores_previous_bylaws_if_the_new_html_cannot_be_saved
    fb = Factbase.new
    with_formula(fb)
    previous = fb.insert
    previous.what = 'bylaws'
    previous.html = 'original'
    previous._job = 15
    records = fb.query('(eq what "bylaws")')
    before = records.each.map(&:to_s)
    guarded = Factbase::Rules.new(fb, '(not (and (exists html) (not (eq html "original"))))')
    error = assert_raises(ArgumentError) { load_it('add-bylaws-html', guarded) }
    assert_includes(error.message, "doesn't match")
    assert_equal(before, records.each.map(&:to_s))
    load_it('add-bylaws-html', fb, { 'job_id' => '16' })
    assert_equal(1, bylaws(fb))
    assert_equal(16, records.each.first._job)
    assert_includes(html(fb), '<strong>10</strong>')
  end

  def test_keeps_the_bylaws_when_there_is_nothing_to_build
    fb = Factbase.new
    with_formula(fb)
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb), fb.to_json)
    without_formula(fb)
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb), fb.to_json)
    with_formula(fb)
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb), fb.to_json)
  end

  def test_renders_award_formulas_with_indented_operators
    fb = Factbase.new
    policy = fb.insert
    policy.what = 'pmp'
    policy.area = 'hr'
    policy.first_bonus = "  (award (give 10 'first'))"
    policy.second_bonus = "(\n  award (give 20 'second'))"
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb), fb.to_json)
    assert_includes(html(fb), '<strong>10</strong>', fb.to_json)
    assert_includes(html(fb), '<strong>20</strong>', fb.to_json)
  end

  def test_keeps_underscores_inside_a_word_of_a_bylaw
    {
      'Penalty for max_hoc_value' => 'max_hoc_value',
      'Penalty for _large_ pulls' => '<em>large</em>'
    }.each do |explain, html|
      fb = Factbase.new
      f = fb.insert
      f.what = 'pmp'
      f.area = 'hr'
      f.hr_penalty = "(award (explain \"#{explain}\") (give 4 \"x\"))"
      load_it('add-bylaws-html', fb)
      assert_includes(fb.query('(eq what "bylaws")').each.to_a.first.html, html, fb.to_json)
    end
  end

  def test_skips_a_formula_that_cannot_be_rendered
    fb = Factbase.new
    with_formula(fb)
    fb.query('(eq what "pmp")').each.first.hr_newer = '(award (frobnicate 5) (give 7 "for something new"))'
    load_it('add-bylaws-html', fb)
    html = fb.query('(eq what "bylaws")').each.to_a.first.html
    assert_includes(html, '<strong>10</strong>', html)
    refute_includes(html, '<strong>7</strong>', html)
  end

  def test_renders_a_formula_of_a_later_pmp_fact
    fb = Factbase.new
    first = fb.insert
    first.what = 'pmp'
    first.area = 'hr'
    first.days_of_running_balance = 56
    second = fb.insert
    second.what = 'pmp'
    second.area = 'hr'
    second.hr_bonus = '(award (give 10 "for nothing"))'
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb), fb.to_json)
    assert_includes(html(fb), '<strong>10</strong>', fb.to_json)
  end

  def test_renders_formulas_of_every_pmp_fact
    fb = Factbase.new
    first = fb.insert
    first.what = 'pmp'
    first.area = 'hr'
    first.first_bonus = '(award (give 10 "for the first thing"))'
    second = fb.insert
    second.what = 'pmp'
    second.area = 'hr'
    second.second_bonus = '(award (give 20 "for the second thing"))'
    load_it('add-bylaws-html', fb)
    assert_includes(html(fb), '<strong>10</strong>', fb.to_json)
    assert_includes(html(fb), '<strong>20</strong>', fb.to_json)
  end

  def test_renders_the_same_property_from_the_first_fact_only
    fb = Factbase.new
    first = fb.insert
    first.what = 'pmp'
    first.area = 'hr'
    first.hr_bonus = '(award (give 10 "for the first thing"))'
    second = fb.insert
    second.what = 'pmp'
    second.area = 'hr'
    second.hr_bonus = '(award (give 20 "for the second thing"))'
    load_it('add-bylaws-html', fb)
    assert_includes(html(fb), '<strong>10</strong>', fb.to_json)
    refute_includes(html(fb), '<strong>20</strong>', fb.to_json)
  end

  def test_refuses_unsafe_link_schemes_in_bylaws
    [
      'javascript:alert(1)',
      'JAVASCRIPT:alert(1)',
      'data:text/html,<script>alert(1)</script>',
      'vbscript:msgbox(1)',
      'ftp://example.com/rules',
      'mailto:user@example.com',
      'file:///etc/passwd'
    ].each do |url|
      rendered = render_explain("See [the rules](#{url}) here")
      refute_includes(rendered, '<a ', "Unsafe URL scheme must not render as a link: #{url}\n#{rendered}")
      refute_match(/href=/i, rendered, rendered)
      assert_includes(rendered, '[the rules]', rendered)
    end
  end

  def test_keeps_safe_http_https_and_relative_links_in_bylaws
    {
      'https://example.com/rules' => '<a href="https://example.com/rules">rules</a>',
      'http://example.com/rules' => '<a href="http://example.com/rules">rules</a>',
      '/docs/rules' => '<a href="/docs/rules">rules</a>',
      'docs/rules' => '<a href="docs/rules">rules</a>',
      './rules' => '<a href="./rules">rules</a>',
      '../rules' => '<a href="../rules">rules</a>',
      '#rules' => '<a href="#rules">rules</a>'
    }.each do |url, expected|
      rendered = render_explain("See [rules](#{url}) here")
      assert_includes(rendered, expected, "Safe URL must render as a link: #{url}\n#{rendered}")
    end
  end

  def test_keeps_a_link_with_an_empty_address_as_plain_text
    ['See [the rules]() here', 'See [the rules](<>) here'].each do |text|
      rendered = render_explain(text)
      refute_match(/href=/i, rendered, "A link with an empty address must stay plain text: #{text}\n#{rendered}")
      assert_includes(rendered, 'the rules', rendered)
    end
  end

  def test_refuses_unsafe_autolinks_in_bylaws
    [
      '<javascript:alert(1)>',
      '<ftp://example.com/rules>',
      '<mailto:user@example.com>',
      '<user@example.com>'
    ].each do |link|
      rendered = render_explain("See #{link} here")
      refute_match(/href=/i, rendered, "Unsafe autolink must not render as a link: #{link}\n#{rendered}")
    end
  end

  def test_keeps_http_autolinks_in_bylaws
    rendered = render_explain('See <https://example.com/rules> here')
    assert_includes(rendered, '<a href="https://example.com/rules">https://example.com/rules</a>', rendered)
  end

  private

  def render_explain(text)
    fb = Factbase.new
    f = fb.insert
    f.what = 'pmp'
    f.area = 'hr'
    f.hr_policy = "(award (explain \"#{text}\") (give 4 \"x\"))"
    load_it('add-bylaws-html', fb)
    html(fb)
  end

  def html(fb)
    fb.query('(eq what "bylaws")').each.to_a.first.html.to_s
  end

  def bylaws(fb)
    fb.query('(eq what "bylaws")').each.to_a.size
  end

  def with_formula(fb)
    fb.query('(and (eq what "pmp") (eq area "hr"))').delete!
    f = fb.insert
    f.what = 'pmp'
    f.area = 'hr'
    f.hr_bonus = '(award (give 10 "for nothing"))'
  end

  def without_formula(fb)
    fb.query('(and (eq what "pmp") (eq area "hr"))').delete!
    f = fb.insert
    f.what = 'pmp'
    f.area = 'hr'
    f.hr_balance = 42
  end
end
