# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestIndexEva < Minitest::Test
  def test_leaves_retired_measurements_untouched
    fb = Factbase.new
    rows =
      Array.new(3) do
        fact = fb.insert
        fact.what = 'earned-value'
        fact.when = Time.utc(2024, 7, 1)
        fact.ev = 15
        fact.ac = 10
        fact.pv = 30
        fact
      end
    rows[0].stale = 'yes'
    rows[1].tombstone = Time.utc(2024, 7, 2)
    load_it('index-eva', fb)
    assert_equal([nil, nil, [1.5]], rows.map { |fact| fact['n_cpi'] }, fb.to_json)
    assert_equal([nil, nil, [0.5]], rows.map { |fact| fact['n_spi'] }, fb.to_json)
  end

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
