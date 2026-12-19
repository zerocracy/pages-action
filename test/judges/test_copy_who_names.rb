# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestCopyWhoNames < Minitest::Test
  def test_compares_text_login_dates_in_utc_when_the_zone_is_absent
    fb = Factbase.new
    { 'later' => '2024-06-02T00:00:00', 'early' => '2024-06-02T01:00:00+02:00' }.each do |name, time|
      identity = fb.insert
      identity.what = 'who-has-name'
      identity.who = 17
      identity.name = name
      identity.when = time
      identity.when = 'unknown'
    end
    payment = fb.insert
    payment.what = 'reconciliation'
    payment.who = 17
    load_it('copy-who-names', fb)
    assert_equal('later', payment.who_name)
  end

  def test_uses_the_latest_identity_when_imported_times_include_offsets
    fb = Factbase.new
    { 'earlier' => Time.utc(2024, 6, 2), 'latest' => '2024-06-01T23:00:00-02:00' }.each do |name, time|
      identity = fb.insert
      identity.what = 'who-has-name'
      identity.who = 17
      identity.name = name
      identity.when = time
    end
    payment = fb.insert
    payment.what = 'reconciliation'
    payment.who = 17
    load_it('copy-who-names', fb)
    assert_equal('latest', payment.who_name)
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
