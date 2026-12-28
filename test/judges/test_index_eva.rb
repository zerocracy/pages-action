# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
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
