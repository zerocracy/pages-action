# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/overwrite'
require_relative '../test__helper'

class TestIndexEva < Minitest::Test
  def test_adds_both_indexes
    fb = Factbase.new
    f = fb.insert
    f.what = 'earned-value'
    f.when = Time.parse('2024-07-01T00:00:00Z')
    f.ev = 50
    f.ac = 100
    f.pv = 25
    load_it('index-eva', fb)
    f = fb.query('(eq what "earned-value")').each.first
    assert_in_delta(0.5, f['n_cpi'].first, 0.001, fb.to_json)
    assert_in_delta(2.0, f['n_spi'].first, 0.001, fb.to_json)
  end

  def test_keeps_imported_dates_read_only_without_losing_later_indices
    fb = Factbase.new
    first = Time.utc(2024, 7, 1)
    second = Time.utc(2024, 7, 2)
    facts =
      [[first.iso8601], [first, second], [second]].map do |times|
        fact = fb.insert
        fact.what = 'earned-value'
        times.each { |time| fact.when = time }
        fact.ev = 50
        fact.ac = 100
        fact.pv = 25
        fact
      end
    facts.first.n_cpi = 0.5
    load_it('index-eva', fb)
    assert_equal([first.iso8601], facts.first['when'])
    assert_equal([first, second], facts[1]['when'])
    assert_equal([0.5], facts.first['n_cpi'])
    assert_nil(facts.first['n_spi'])
    assert_nil(facts[1]['n_cpi'])
    assert_nil(facts[1]['n_spi'])
    assert_equal([0.5], facts.last['n_cpi'])
    assert_equal([2.0], facts.last['n_spi'])
  end

  def test_checks_creation_times_before_writing_indices_to_a_dated_observation
    fb = Factbase.new
    first = Time.utc(2024, 7, 1)
    second = Time.utc(2024, 7, 2)
    observations =
      [[first.to_s], [first, second], [second]].map do |created|
        fact = fb.insert
        fact.what = 'earned-value'
        fact.when = first
        created.each { |stamp| fact._time = stamp }
        fact.ev = 50
        fact.ac = 100
        fact.pv = 25
        fact
      end
    load_it('index-eva', fb)
    assert_equal([first.to_s], observations.first['_time'])
    assert_equal([first, second], observations[1]['_time'])
    observations.first(2).each do |fact|
      assert_nil(fact['n_cpi'])
      assert_nil(fact['n_spi'])
    end
    assert_equal([0.5], observations.last['n_cpi'])
    assert_equal([2.0], observations.last['n_spi'])
  end

  def test_computes_cost_performance_before_planned_value_arrives
    fb = Factbase.new
    cost = fb.insert
    cost.what = 'earned-value'
    cost.when = Time.utc(2024, 7, 1)
    cost.ev = 30
    cost.ac = 40
    load_it('index-eva', fb)
    assert_equal([0.75], cost['n_cpi'], fb.to_json)
    assert_nil(cost['n_spi'], fb.to_json)
    cost.pv = 20
    load_it('index-eva', fb)
    assert_equal([0.75], cost['n_cpi'], fb.to_json)
    assert_equal([1.5], cost['n_spi'], fb.to_json)
  end

  def test_computes_schedule_performance_before_actual_cost_arrives
    fb = Factbase.new
    plan = fb.insert
    plan.what = 'earned-value'
    plan.when = Time.utc(2024, 8, 1)
    plan.ev = 45
    plan.pv = 90
    load_it('index-eva', fb)
    assert_nil(plan['n_cpi'], fb.to_json)
    assert_equal([0.5], plan['n_spi'], fb.to_json)
    plan.ac = 20
    load_it('index-eva', fb)
    assert_equal([2.25], plan['n_cpi'], fb.to_json)
    assert_equal([0.5], plan['n_spi'], fb.to_json)
  end

  def test_uses_the_first_denominator_even_when_another_value_is_zero
    fb = Factbase.new
    [false, true].each do |zero_first|
      f = fb.insert
      f.what = 'earned-value'
      f.when = Time.parse('2024-07-01T00:00:00Z')
      f.ev = 50
      (zero_first ? [0, 100] : [100, 0]).each { |cost| f.ac = cost }
      (zero_first ? [0, 25] : [25, 0]).each { |value| f.pv = value }
    end
    load_it('index-eva', fb)
    facts = fb.query('(eq what "earned-value")').each.to_a
    usable = facts.find { |f| f.ac == 100 }
    assert_equal([0.5], usable['n_cpi'])
    assert_equal([2.0], usable['n_spi'])
    zero = facts.find { |f| f.ac.zero? }
    assert_nil(zero['n_cpi'])
    assert_nil(zero['n_spi'])
  end

  def test_withdraws_an_existing_index_when_its_denominator_is_corrected_to_zero
    fb = Factbase.new
    fact = fb.insert
    fact._id = 42
    fact.what = 'earned-value'
    fact.when = Time.utc(2024, 7, 1)
    fact.ac = 100
    fact.pv = 25
    fact.ev = 50
    load_it('index-eva', fb)
    current = -> { fb.query('(eq _id 42)').each.first }
    assert_equal([[0.5], [2.0]], [current.call['n_cpi'], current.call['n_spi']])
    Fbe.overwrite(current.call, 'ac', [0, 100], fb: fb)
    load_it('index-eva', fb)
    assert_nil(current.call['n_cpi'])
    assert_equal([2.0], current.call['n_spi'])
    Fbe.overwrite(current.call, { 'ac' => [100, 0], 'pv' => 0.0 }, fb: fb)
    load_it('index-eva', fb)
    assert_equal([0.5], current.call['n_cpi'])
    assert_nil(current.call['n_spi'])
    assert_equal([50], current.call['ev'])
  end

  def test_withdraws_both_cached_indices_without_losing_the_fact
    fb = Factbase.new
    fact = fb.insert
    fact._id = 57
    fact.what = 'earned-value'
    fact.when = Time.utc(2024, 8, 1)
    fact.ac = 0
    fact.pv = 0
    fact.ev = 50
    fact.n_cpi = 0.5
    fact.n_spi = 2.0
    2.times { load_it('index-eva', fb) }
    facts = fb.query('(eq _id 57)').each.to_a
    assert_equal(1, facts.size)
    assert_nil(facts.first['n_cpi'])
    assert_nil(facts.first['n_spi'])
    assert_equal([50], facts.first['ev'])
  end

  def test_keeps_processing_an_anonymous_fact_with_a_cached_index
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'earned-value'
    fact.when = Time.utc(2024, 7, 1)
    fact.ac = 0
    fact.pv = 25
    fact.ev = 50
    fact.n_cpi = 0.5
    load_it('index-eva', fb)
    assert_nil(fact['_id'])
    assert_equal([0.5], fact['n_cpi'])
    assert_equal([2.0], fact['n_spi'])
  end

  def test_keeps_unit_indexes_for_equal_amounts_beyond_float_range
    fb = Factbase.new
    f = fb.insert
    f.what = 'earned-value'
    f.when = Time.parse('2024-07-01T00:00:00Z')
    f.ev = 10**400
    f.ac = 10**400
    f.pv = 10**400
    load_it('index-eva', fb)
    f = fb.query('(eq what "earned-value")').each.first
    assert_equal([1.0, 1.0], [f['n_cpi'].first, f['n_spi'].first])
  end
end
