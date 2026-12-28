# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'time'
require_relative '../test__helper'

class TestLatestAssessment < Minitest::Test
  def test_keeps_the_recorded_origin_of_an_unchanged_assessment_summary
    fb = Factbase.new
    a = fb.insert
    a.what = 'assessment'
    a.when = Time.utc(2024, 6, 10)
    a.text = 'The nightly report is publishing successfully.'
    options = { 'today' => '2024-06-15T00:00:00Z' }
    load_it('latest-assessment', fb, options.merge('job_id' => '41'))
    summary = fb.query('(eq what "latest-assessment")')
    previous = summary.each.first
    origin = [previous._id, previous._time, previous._job]
    assert_equal(41, origin.last)
    load_it('latest-assessment', fb, options.merge('job_id' => '42'))
    current = summary.each.first
    assert_equal(origin, [current._id, current._time, current._job])
    older = fb.insert
    older.what = 'assessment'
    older.when = Time.utc(2024, 6, 1)
    older.text = 'The nightly report was introduced.'
    load_it('latest-assessment', fb, options)
    assert_equal([2], summary.each.map(&:total))
    assert_equal([a.text], summary.each.map(&:text))
  end

  def test_refreshes_the_summary_using_only_assessments_available_today
    fb = Factbase.new
    stale = fb.insert
    stale.what = 'latest-assessment'
    stale.text = 'Stale summary'
    %w[2024-07-01 2024-07-05 2024-07-06].each do |day|
      assessment = fb.insert
      assessment.what = 'assessment'
      assessment.when = Time.parse("#{day}T00:00:00Z")
      assessment.text = "Assessment on #{day}"
    end
    incomplete = fb.insert
    incomplete.what = 'assessment'
    incomplete.when = Time.parse('2024-07-04T00:00:00Z')
    load_it('latest-assessment', fb, 'today' => '2024-07-05T00:00:00Z')
    summaries = fb.query('(eq what "latest-assessment")').each.to_a
    assert_equal(1, summaries.size, fb.to_json)
    assert_equal('Assessment on 2024-07-05', summaries.first.text, fb.to_json)
    assert_equal(Time.parse('2024-07-05T00:00:00Z'), summaries.first.when, fb.to_json)
    assert_equal(2, summaries.first.total, fb.to_json)
  end

  def test_uses_a_nonblank_text_value_from_the_latest_assessment
    fb = Factbase.new
    earlier = fb.insert
    earlier.what = 'assessment'
    earlier.when = Time.parse('2024-07-01T00:00:00Z')
    earlier.text = 'Previous assessment'
    latest = fb.insert
    latest.what = 'assessment'
    latest.when = Time.parse('2024-07-03T00:00:00Z')
    latest.text = '   '
    latest.text = 'Current assessment'
    load_it('latest-assessment', fb, 'today' => '2024-07-05T00:00:00Z')
    summary = fb.query('(eq what "latest-assessment")').each.first
    assert_equal('Current assessment', summary.text)
    assert_equal(latest.when, summary.when)
    assert_equal(2, summary.total)
  end

  def test_withdrawing_an_assessment_changes_both_the_summary_and_its_count
    fb = Factbase.new
    sources =
      %w[original interim retracted].each_with_index.map do |text, index|
        source = fb.insert
        source.what = 'assessment'
        source.text = text
        source.when = Time.utc(2024, 7, index + 1)
        source
      end
    options = { 'today' => '2024-07-06T00:00:00Z' }
    summary = fb.query('(eq what "latest-assessment")')
    load_it('latest-assessment', fb, options)
    assert_equal([['retracted', 3]], summary.each.map { |s| [s.text, s.total] })
    sources.last.tombstone = Time.utc(2024, 7, 4)
    sources[1].stale = 'yes'
    load_it('latest-assessment', fb, options)
    assert_equal([['original', 1]], summary.each.map { |s| [s.text, s.total] })
    sources.first.stale = 'yes'
    load_it('latest-assessment', fb, options)
    assert_empty(summary.each.to_a)
    assert_equal(3, fb.query('(eq what "assessment")').each.count)
  end

  def test_removes_a_stale_summary_when_no_assessments_remain
    fb = Factbase.new
    stale = fb.insert
    stale.what = 'latest-assessment'
    stale.text = 'Stale summary'
    load_it('latest-assessment', fb)
    assert_empty(fb.query('(eq what "latest-assessment")').each.to_a, fb.to_json)
  end

  def test_ignores_assessments_with_empty_or_whitespace_text
    fb = Factbase.new
    valid = fb.insert
    valid.what = 'assessment'
    valid.when = Time.parse('2024-07-01T00:00:00Z')
    valid.text = 'Valid assessment'
    blank = fb.insert
    blank.what = 'assessment'
    blank.when = Time.parse('2024-07-02T00:00:00Z')
    blank.text = "  \n\t "
    empty = fb.insert
    empty.what = 'assessment'
    empty.when = Time.parse('2024-07-03T00:00:00Z')
    empty.text = '   '
    load_it('latest-assessment', fb, 'today' => '2024-07-05T00:00:00Z')
    summaries = fb.query('(eq what "latest-assessment")').each.to_a
    assert_equal(1, summaries.size, fb.to_json)
    assert_equal('Valid assessment', summaries.first.text, fb.to_json)
    assert_equal(1, summaries.first.total, fb.to_json)
  end
end
