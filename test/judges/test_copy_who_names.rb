# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require_relative '../test__helper'

class TestCopyWhoNames < Minitest::Test
  def test_keeps_award_recipients_with_the_same_numeric_id_on_different_providers_separate
    fb = Factbase.new
    awards =
      %w[github gitlab].each_with_index.map do |site, day|
        identity = fb.insert
        identity.what = 'who-has-name'
        identity.where = site
        identity.where = 'gitlab' if site == 'github'
        identity.who = 42
        identity.name = "login-#{site}"
        identity.when = Time.utc(2024, 6, day + 1)
        award = fb.insert
        award.what = 'award'
        award.who = 42
        award.where = site unless site == 'github'
        award.when = Time.utc(2024, 6, 4)
        award.award = 5
        award.why = 'for contributing'
        award
      end
    legacy = fb.insert
    legacy.what = 'award'
    legacy.who = 42
    legacy.where = 'github'
    legacy.where = 'gitlab'
    legacy.when = Time.utc(2024, 6, 4)
    legacy.award = 5
    legacy.why = 'for contributing'
    load_it('copy-who-names', fb)
    assert_equal(%w[login-github login-gitlab], awards.map(&:who_name))
    assert_nil(legacy['who_name'])
  end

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

  def test_uses_the_first_nonblank_value_of_an_identity_name
    fb = Factbase.new
    identity = fb.insert
    identity.what = 'who-has-name'
    identity.who = 42
    ['  ', "\u00a0", 'alice', 'secondary'].each { |name| identity.name = name }
    award = fb.insert
    award.what = 'award'
    award.when = Time.utc(2024, 6, 1)
    award.why = 'for contributing'
    award.who = 42
    award.award = 10
    load_it('copy-who-names', fb)
    assert_equal(['alice'], award['who_name'], fb.to_json)
  end

  def test_copies_the_login_without_the_padding_of_an_imported_identity
    fb = Factbase.new
    identity = fb.insert
    identity.what = 'who-has-name'
    identity.who = 42
    identity.name = "  alice-b \t"
    payout = fb.insert
    payout.what = 'reconciliation'
    payout.who = 42
    payout.when = Time.utc(2024, 6, 1)
    load_it('copy-who-names', fb)
    assert_equal(['alice-b'], payout['who_name'])
    assert_equal("  alice-b \t", identity.name)
  end

  def test_preserves_imported_awards_and_copies_the_name_to_later_writable_recipients
    fb = Factbase.new
    identity = fb.insert
    identity.what = 'who-has-name'
    identity.who = 42
    identity.name = 'alice'
    awards =
      ['2024-06-01T12:30:00Z', Time.utc(2024, 6, 2), Time.utc(2024, 6, 3)].map do |stamp|
        award = fb.insert
        award.award = 5
        award.why = 'for contributing'
        award.who = 42
        award.when = stamp
        award
      end
    awards[1].when = Time.utc(2024, 6, 2, 12)
    undated = fb.insert
    undated.award = 5
    undated.who = 42
    undated.why = 'for contributing'
    imported = fb.insert
    imported.what = 'reconciliation'
    imported.who = 42
    imported._time = '2024-06-03 13:00:00 UTC'
    current = fb.insert
    current.what = 'reconciliation'
    current.who = 42
    load_it('copy-who-names', fb)
    assert_equal(['2024-06-01T12:30:00Z'], awards.first['when'])
    assert_equal([Time.utc(2024, 6, 2), Time.utc(2024, 6, 2, 12)], awards[1]['when'])
    assert_nil(awards[0]['who_name'])
    assert_nil(awards[1]['who_name'])
    assert_nil(undated['who_name'])
    assert_nil(imported['who_name'])
    assert_equal(['alice'], awards.last['who_name'])
    assert_equal(['alice'], current['who_name'])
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
    blank.name = "\u2003"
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
