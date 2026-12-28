# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestCopyWhoNames < Minitest::Test
  def test_uses_only_names_available_at_the_reporting_instant
    fb = Factbase.new
    %w[alice later].each_with_index do |login, index|
      identity = fb.insert
      identity.what = 'who-has-name'
      identity.who = 42
      identity.name = login
      identity.when = Time.utc(2024, 6, 2, 10, 0, index)
    end
    future = fb.insert
    future.what = 'who-has-name'
    future.who = 99
    future.name = 'future'
    future.when = Time.utc(2024, 7, 1)
    awards =
      [42, 99].map do |user|
        fact = fb.insert
        fact.what = 'award'
        fact.award = 5
        fact.why = 'for contributing'
        fact.when = Time.utc(2024, 6, 1)
        fact.who = user
        fact
      end
    load_it('copy-who-names', fb, 'today' => '2024-06-02T12:00:00+02:00')
    assert_equal(['alice'], awards.first['who_name'], fb.to_json)
    assert_nil(awards.last['who_name'], fb.to_json)
  end

  def test_looks_up_identities_only_if_a_recipient_needs_a_name
    fb = Factbase.new
    identity = fb.insert
    identity.what = 'who-has-name'
    identity.who = 42
    identity.name = 'jeff'
    existing = fb.insert
    existing.what = 'award'
    existing.who = 42
    existing.who_name = 'jeff'
    queries = []
    fb.define_singleton_method(:query) do |term, *args|
      queries << term.to_s
      super(term, *args)
    end
    load_it('copy-who-names', fb)
    refute(queries.any? { |q| q.include?('(exists name)') }, queries.inspect)
    award = fb.insert
    award.what = 'award'
    award.who = 42
    award.when = Time.utc(2026, 1, 1)
    award.award = 1
    award.why = 'for contributing'
    load_it('copy-who-names', fb)
    assert_equal('jeff', award.who_name)
  end

  def test_uses_the_first_nonblank_value_of_an_identity_name
    fb = Factbase.new
    identity = fb.insert
    identity.what = 'who-has-name'
    identity.who = 42
    ['  ', 'alice', 'secondary'].each { |name| identity.name = name }
    award = fb.insert
    award.what = 'award'
    award.when = Time.utc(2024, 6, 1)
    award.why = 'for contributing'
    award.who = 42
    award.award = 10
    load_it('copy-who-names', fb)
    assert_equal(['alice'], award['who_name'], fb.to_json)
  end

  def test_copies_the_name_to_a_fact_of_the_same_person
    fb = Factbase.new
    n = fb.insert
    n.what = 'who-has-name'
    n.who = 42
    n.name = 'jeff'
    n.when = Time.parse('2024-07-01T00:00:00Z')
    f = fb.insert
    f.what = 'award'
    f.award = 1
    f.when = n.when
    f.why = 'for contributing'
    f.who = 42
    load_it('copy-who-names', fb)
    assert_equal(['jeff'], fb.query('(eq what "award")').each.first['who_name'], fb.to_json)
  end

  def test_ignores_empty_and_whitespace_only_names
    fb = Factbase.new
    valid = fb.insert
    valid.what = 'who-has-name'
    valid.who = 42
    valid.name = 'jeff'
    valid.when = Time.parse('2024-07-01T00:00:00Z')
    blank = fb.insert
    blank.what = 'who-has-name'
    blank.who = 42
    blank.name = '   '
    blank.when = Time.parse('2024-07-02T00:00:00Z')
    empty = fb.insert
    empty.what = 'who-has-name'
    empty.who = 99
    empty.name = "\t\n "
    empty.when = Time.parse('2024-07-02T00:00:00Z')
    first = fb.insert
    first.what = 'award'
    first.award = 1
    first.when = valid.when
    first.why = 'for contributing'
    first.who = 42
    second = fb.insert
    second.what = 'award'
    second.award = 2
    second.when = valid.when
    second.why = 'for contributing'
    second.who = 99
    load_it('copy-who-names', fb)
    assert_equal(['jeff'], first['who_name'], fb.to_json)
    assert_nil(second['who_name'], fb.to_json)
  end
end
