# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/rules'
require 'factbase/tallied'
require 'fbe/overwrite'
require 'time'
require_relative '../test__helper'

class TestNormalizeMetrics < Minitest::Test
  def test_keeps_the_same_baseline_when_an_unrelated_property_of_a_tied_fact_changes
    fb = Factbase.new
    [[2, 1, 20], [10, 1, 40], [3, 8, 60]].each do |id, day, count|
      f = fb.insert
      f._id = id
      f.what = 'quantity-of-deliverables'
      f.when = Time.utc(2024, 7, day)
      f.total_issues = count
      f.note = 'original'
    end
    read = -> { fb.query('(always)').each.sort_by(&:total_issues).map(&:n_total_issues) }
    load_it('normalize-metrics', fb)
    expected = [0.0, 1.0, 2.0]
    assert_equal(expected, read.call)
    Fbe.overwrite(fb.query('(eq _id 2)').each.first, 'note', 'edited')
    load_it('normalize-metrics', fb)
    assert_equal(expected, read.call)
  end

  def test_drops_a_cached_average_when_falling_back_to_raw_samples
    fb = Factbase.new
    f = fb.insert
    f._id = 1
    f.what = 'quality-of-service'
    f.when = Time.utc(2024, 6, 1)
    f.average_issue_lifetime = 15
    f.some_issue_lifetime = 10
    load_it('normalize-metrics', fb)
    assert_equal([0.0], f['n_average_issue_lifetime'])
    Fbe.overwrite(f, 'average_issue_lifetime', 'unknown')
    load_it('normalize-metrics', fb)
    row = fb.query('(eq _id 1)').each.first
    assert_nil(row['n_average_issue_lifetime'])
    assert_equal([0.0], row['n_some_issue_lifetime'])
    assert_equal(['unknown'], row['average_issue_lifetime'])
    counted = Factbase::Tallied.new(fb)
    load_it('normalize-metrics', counted)
    assert_predicate(counted.churn, :zero?)
  end

  def test_removes_obsolete_values_from_imported_metrics_without_losing_other_series
    fb = Factbase.new
    f = fb.insert
    f.what = 'quantity-of-deliverables'
    f.when = Time.utc(2024, 6, 1)
    f.total_issues = 'unknown'
    f.n_total_issues = 1.0
    f.some_review_time = 10
    f.some_review_time = 'unavailable'
    f.n_some_review_time = 0.5
    f.n_other = 3
    load_it('normalize-metrics', fb)
    row = fb.query('(always)').each.first
    assert_nil(row['n_total_issues'])
    assert_nil(row['n_some_review_time'])
    assert_equal([3], row['n_other'])
    assert_equal([10, 'unavailable'], row['some_review_time'])
  end

  def test_does_not_replace_a_ratio_on_a_shared_fact_id
    with_shared_id do |f|
      f.average_issue_lifetime = 'unknown'
      f.n_average_issue_lifetime = 0.5
    end
  end

  def test_does_not_delete_an_obsolete_sample_on_a_shared_fact_id
    with_shared_id do |f|
      f.average_issue_lifetime = 10
      f.n_some_issue_lifetime = 0.5
    end
  end

  def test_does_not_recompute_an_existing_ratio_on_a_shared_fact_id
    with_shared_id do |f|
      f.average_issue_lifetime = 10
      f.n_average_issue_lifetime = 0.5
    end
  end

  def test_recomputes_when_an_earlier_sample_arrives
    fb = Factbase.new
    later = fb.insert
    later._id = 1
    later.what = 'quality-of-service'
    later.when = Time.parse('2024-01-08T00:00:00Z')
    later.average_issue_lifetime = 200
    load_it('normalize-metrics', fb)
    earlier = fb.insert
    earlier._id = 2
    earlier.what = 'quality-of-service'
    earlier.when = Time.parse('2024-01-01T00:00:00Z')
    earlier.average_issue_lifetime = 100
    load_it('normalize-metrics', fb)
    f = fb.query('(eq average_issue_lifetime 200)').each.to_a.first
    assert_in_delta(1.0, f['n_average_issue_lifetime'].first, 0.0001, fb.to_json)
  end

  def test_keeps_the_sample_metric_when_its_replacement_is_rejected
    fb = Factbase.new
    fact = fb.insert
    fact._id = 42
    fact.what = 'quality-of-service'
    fact.when = Time.utc(2024, 7, 1)
    fact.some_issue_lifetime = 12
    fact.n_some_issue_lifetime = 0.0
    fact.average_issue_lifetime = 12
    before = fb.export
    guarded = Factbase::Rules.new(fb, '(absent n_average_issue_lifetime)')
    error = assert_raises(ArgumentError) { load_it('normalize-metrics', guarded) }
    assert_includes(error.message, "doesn't match")
    assert_equal(before, fb.export)
    load_it('normalize-metrics', fb)
    updated = fb.query('(eq _id 42)').each.first
    assert_nil(updated['n_some_issue_lifetime'])
    assert_equal([0.0], updated['n_average_issue_lifetime'])
    assert_equal([12], updated['some_issue_lifetime'])
  end

  def test_removes_normalized_samples_when_averages_arrive
    values = [10, 20]
    %w[quantity-of-deliverables quality-of-service].each do |what|
      fb = Factbase.new
      facts =
        values.each_with_index.map do |value, day|
          fact = fb.insert
          fact._id = day + 1
          fact.what = what
          fact.when = Time.utc(2026, 10, day + 1)
          fact.some_issue_lifetime = value
          fact.some_review_lifetime = value
          fact
        end
      load_it('normalize-metrics', fb)
      assert_equal([[0.0], [1.0]], facts.map { |f| f['n_some_issue_lifetime'] })
      facts.each { |f| f.average_issue_lifetime = f.some_issue_lifetime }
      load_it('normalize-metrics', fb)
      facts = fb.query('(always)').each.sort_by(&:_id)
      facts.each { |f| assert_nil(f['n_some_issue_lifetime'], fb.to_json) }
      assert_equal([[0.0], [1.0]], facts.map { |f| f['n_average_issue_lifetime'] })
      assert_equal([[0.0], [1.0]], facts.map { |f| f['n_some_review_lifetime'] })
      assert_equal([[10], [20]], facts.map { |f| f['some_issue_lifetime'] })
      load_it('normalize-metrics', fb)
      facts = fb.query('(always)').each.sort_by(&:_id)
      facts.each { |f| assert_nil(f['n_some_issue_lifetime'], fb.to_json) }
    end
  end

  def test_keeps_zero_for_equal_values_beyond_float_range
    fb = Factbase.new
    2.times do |day|
      f = fb.insert
      f.what = 'quantity-of-deliverables'
      f.when = Time.parse("2024-01-0#{day + 1}T00:00:00Z")
      f.total_issues = 10**400
    end
    load_it('normalize-metrics', fb)
    assert_equal([0.0, 0.0], fb.query('(always)').each.map { |f| f['n_total_issues'].first })
  end

  def test_keeps_zero_for_equal_raw_samples_beyond_float_range
    fb = Factbase.new
    2.times do |day|
      f = fb.insert
      f.what = 'quality-of-service'
      f.when = Time.parse("2024-01-0#{day + 1}T00:00:00Z")
      f.some_issue_lifetime = 10**400
    end
    load_it('normalize-metrics', fb)
    assert_equal([0.0, 0.0], fb.query('(always)').each.map { |f| f['n_some_issue_lifetime'].first })
  end

  def test_uses_raw_samples_when_the_reported_average_is_unusable
    fb = Factbase.new
    facts =
      [Float::NAN, 'unknown', 20].map.with_index do |average, day|
        sample = fb.insert
        sample._id = day + 1
        sample.what = 'quality-of-service'
        sample.when = Time.utc(2024, 1, day + 1)
        sample.average_issue_lifetime = average
        sample.some_issue_lifetime = 10 * (day + 1)
        sample
      end
    load_it('normalize-metrics', fb)
    assert_equal([0.0], facts[0]['n_some_issue_lifetime'])
    assert_equal([1.0], facts[1]['n_some_issue_lifetime'])
    assert_nil(facts[0]['n_average_issue_lifetime'])
    assert_nil(facts[1]['n_average_issue_lifetime'])
    assert_nil(facts[2]['n_some_issue_lifetime'])
    assert_equal([0.0], facts[2]['n_average_issue_lifetime'])
    tallied = Factbase::Tallied.new(fb)
    load_it('normalize-metrics', tallied)
    assert_predicate(tallied.churn, :zero?, tallied.churn.to_s)
  end

  def test_cleans_stale_sample_values_when_the_average_is_unusable
    normalized =
      [nil, 'bad', 0, 10].map do |raw|
        fb = Factbase.new
        fact = fb.insert
        fact._id = 1
        fact.what = 'quality-of-service'
        fact.when = Time.utc(2024, 1, 1)
        fact.average_issue_lifetime = 'unknown'
        fact.some_issue_lifetime = raw unless raw.nil?
        fact.n_some_issue_lifetime = 0.5
        load_it('normalize-metrics', fb)
        fb.query('(eq _id 1)').each.first['n_some_issue_lifetime']
      end
    assert_equal([nil, nil, nil, [0.0]], normalized)
  end

  def test_validates_only_the_first_value_of_scalar_metrics_and_all_values_of_raw_samples
    fb = Factbase.new
    [10.0, 20.0].each_with_index do |value, day|
      fact = fb.insert
      fact.what = 'quality-of-service'
      fact.when = Time.utc(2024, 1, day + 1)
      [value, Float::NAN].each { |number| fact.average_issue_lifetime = number }
      fact.some_issue_lifetime = 42.0
      [value, Float::INFINITY].each { |number| fact.some_review_time = number }
    end
    load_it('normalize-metrics', fb)
    rows = fb.query('(always)').each.sort_by(&:when)
    assert_equal([[0.0], [1.0]], rows.map { |row| row['n_average_issue_lifetime'] }, fb.to_json)
    rows.each do |row|
      assert_nil(row['n_some_issue_lifetime'], fb.to_json)
      assert_nil(row['n_some_review_time'], fb.to_json)
    end
  end

  def test_skips_non_finite_and_non_numeric_metric_values
    fb = Factbase.new
    first = fb.insert
    first.what = 'quality-of-service'
    first.when = Time.parse('2024-01-01T00:00:00Z')
    first.average_issue_lifetime = Float::NAN
    first.some_review_time = Float::INFINITY
    first.total_issues = 'bad'
    second = fb.insert
    second.what = 'quality-of-service'
    second.when = Time.parse('2024-01-02T00:00:00Z')
    second.average_issue_lifetime = 10
    second.some_review_time = 20
    second.total_issues = 30
    third = fb.insert
    third.what = 'quality-of-service'
    third.when = Time.parse('2024-01-03T00:00:00Z')
    third.average_issue_lifetime = 10**400
    third.some_review_time = 40
    third.total_issues = 60
    load_it('normalize-metrics', fb)
    assert_nil(first['n_average_issue_lifetime'], fb.to_json)
    assert_nil(first['n_some_review_time'], fb.to_json)
    assert_nil(first['n_total_issues'], fb.to_json)
    assert_in_delta(0.0, second['n_average_issue_lifetime'].first, 0.0001, fb.to_json)
    assert_in_delta(1.0, third['n_some_review_time'].first, 0.0001, fb.to_json)
    assert_nil(third['n_average_issue_lifetime'], fb.to_json)
  end

  private

  def with_shared_id
    fb = Factbase.new
    note = fb.insert
    note._id = 7
    note.what = 'note'
    note.text = 'Keep this record'
    f = fb.insert
    f._id = 7
    f.what = 'quality-of-service'
    f.when = Time.utc(2024, 6, 1)
    yield(f)
    before = fb.export
    loog = Loog::Buffer.new
    load_it('normalize-metrics', fb, {}, loog)
    assert_equal(before, fb.export)
    assert_includes(loog.to_s, 'shared')
  end
end
