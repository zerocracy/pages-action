# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/rules'
require 'factbase/tallied'
require 'fbe/award'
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

  def test_publishes_formulas_with_comments_before_the_award_operator
    fb = Factbase.new
    policy = fb.insert
    policy.what = 'pmp'
    policy.area = 'hr'
    policy.first_bonus = "# Adopted in May\n  # Updated in June\n(award (give 10 'first'))"
    policy.second_bonus = "( # Bonus formula\n award (give 20 'second'))"
    policy.note = "# (award (give 30 'retired'))\nThe old bonus is retired."
    policy.current_bonus = "(award (explain 'See #154') (give 40 'current'))"
    assert_equal(10, Fbe::Award.new(policy.first_bonus).bill.points)
    assert_equal(20, Fbe::Award.new(policy.second_bonus).bill.points)
    load_it('add-bylaws-html', fb)
    rendered = html(fb)
    assert_includes(rendered, '<strong>10</strong>')
    assert_includes(rendered, '<strong>20</strong>')
    refute_includes(rendered, '<strong>30</strong>')
    assert_includes(rendered, 'See #154')
  end

  def test_replaces_the_published_bylaws_when_the_only_new_rule_starts_with_a_comment
    fb = Factbase.new
    with_formula(fb)
    load_it('add-bylaws-html', fb)
    assert_includes(html(fb), '<strong>10</strong>')
    fb.query('(eq what "pmp")').delete!
    policy = fb.insert
    policy.what = 'pmp'
    policy.area = 'hr'
    policy.hr_bonus = "# New rate from June\n(award (give 25 'for a review'))"
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb))
    assert_includes(html(fb), '<strong>25</strong>')
    refute_includes(html(fb), '<strong>10</strong>')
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

  def test_a_markdown_image_keeps_the_bylaws_well_formed_in_the_report
    fb = Factbase.new
    rule = fb.insert
    rule.what = 'pmp'
    rule.area = 'hr'
    rule.hr_bonus = '(award (explain "See ![scale](https://example.org/scale.png)") (give 10 "for reviews"))'
    load_it('add-bylaws-html', fb)
    xml = Nokogiri::XML("<columns>#{html(fb)}</columns>", &:strict)
    assert_equal('https://example.org/scale.png', xml.at_xpath('/columns/p/img[@alt="scale"]')['src'])
    assert_equal('10', xml.at_xpath('/columns/p/strong').text)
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

  def test_keeps_the_policy_sharing_the_id_of_stale_bylaws
    fb = Factbase.new
    with_formula(fb)
    fb.query('(eq what "pmp")').each.first._id = 7
    stale = fb.insert
    stale._id = 7
    stale.what = 'bylaws'
    stale.html = 'previous'
    before = fb.export
    loog = Loog::Buffer.new
    load_it('add-bylaws-html', fb, {}, loog)
    assert_equal(before, fb.export)
    assert_includes(loog.to_s, 'bylaws ID is shared')
  end

  def test_failed_write_preserves_both_identical_copies
    fb = Factbase.new
    with_formula(fb)
    2.times do
      previous = fb.insert
      previous.what = 'bylaws'
      previous._id = 7
      previous.html = 'original'
    end
    before = fb.export
    guarded = Factbase::Rules.new(fb, '(not (and (exists html) (not (eq html "original"))))')
    assert_raises(ArgumentError) { load_it('add-bylaws-html', guarded) }
    assert_equal(before, fb.export)
  end

  def test_can_replace_two_bylaws_sharing_an_id_with_each_other
    fb = Factbase.new
    with_formula(fb)
    2.times do
      stale = fb.insert
      stale._id = 7
      stale.what = 'bylaws'
      stale.html = 'previous'
    end
    load_it('add-bylaws-html', fb)
    assert_equal(1, bylaws(fb))
    assert_includes(html(fb), '<strong>10</strong>')
  end

  private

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
