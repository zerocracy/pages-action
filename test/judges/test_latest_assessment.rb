# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'fbe/overwrite'
require 'time'
require_relative '../test__helper'

class TestLatestAssessment < Minitest::Test
  def test_retains_a_valid_historical_summary_among_ties
    fb = Factbase.new
    stamp = Time.utc(2024, 6, 10)
    %w[Pending Verified].each_with_index do |text, index|
      assessment = fb.insert
      assessment._id = index + 1
      assessment.what = 'assessment'
      assessment.text = text
      assessment.when = stamp
    end
    recorded = fb.insert
    recorded.what = 'latest-assessment'
    recorded.text = 'Pending'
    recorded.when = stamp
    recorded.total = 2
    recorded._id = 42
    recorded._job = 31
    recorded._time = Time.utc(2024, 6, 11)
    options = { 'today' => '2024-06-15T00:00:00Z', 'job_id' => '32' }
    load_it('latest-assessment', fb, options)
    latest = fb.query('(eq what "latest-assessment")')
    assert_equal(
      [[42, 31, Time.utc(2024, 6, 11), stamp, 'Pending', 2]],
      latest.each.map { |f| [f._id, f._job, f._time, f.when, f.text, f.total] }
    )
    Fbe.overwrite(fb.query('(eq _id 1)').each.first, 'text', 'Revised', fb: fb)
    load_it('latest-assessment', fb, options)
    assert_equal([[32, stamp, 'Verified', 2]], latest.each.map { |f| [f._job, f.when, f.text, f.total] })
  end

  def test_keeps_the_same_summary_when_a_tied_assessment_changes_its_note
    fb = Factbase.new
    %w[Verified Pending].each_with_index do |text, index|
      assessment = fb.insert
      assessment._id = index + 1
      assessment.what = 'assessment'
      assessment.text = text
      assessment.when = Time.utc(2024, 6, 10)
      assessment.note = 'Original note'
    end
    options = { 'today' => '2024-06-15T00:00:00Z' }
    load_it('latest-assessment', fb, options.merge('job_id' => '31'))
    summary = fb.query('(eq what "latest-assessment")')
    original = summary.each.first
    assert_equal(['Verified', Time.utc(2024, 6, 10), 2], [original.text, original.when, original.total])
    Fbe.overwrite(fb.query('(eq _id 1)').each.first, 'note', 'Reviewed', fb: fb)
    load_it('latest-assessment', fb, options.merge('job_id' => '32'))
    assert_equal([[31, 'Verified']], summary.each.map { |fact| [fact._job, fact.text] })
  end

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
    latest.text = "\u00a0"
    latest.text = "Current\u00a0assessment"
    load_it('latest-assessment', fb, 'today' => '2024-07-05T00:00:00Z')
    summary = fb.query('(eq what "latest-assessment")').each.first
    assert_equal("Current\u00a0assessment", summary.text)
    assert_equal(latest.when, summary.when)
    assert_equal(2, summary.total)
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
    empty.text = "\u2003"
    load_it('latest-assessment', fb, 'today' => '2024-07-05T00:00:00Z')
    summaries = fb.query('(eq what "latest-assessment")').each.to_a
    assert_equal(1, summaries.size, fb.to_json)
    assert_equal('Valid assessment', summaries.first.text, fb.to_json)
    assert_equal(1, summaries.first.total, fb.to_json)
  end

  def test_collapses_two_matching_summaries_even_when_the_first_is_current
    fb = Factbase.new
    source = fb.insert
    source.what = 'assessment'
    source.when = Time.utc(2024, 6, 15)
    source.text = 'Current'
    2.times do |index|
      summary = fb.insert
      summary._id = index + 1
      summary.what = 'latest-assessment'
      summary.when = source.when
      summary.text = source.text
      summary.total = 1
    end
    load_it('latest-assessment', fb, 'today' => '2024-06-16T00:00:00Z')
    summaries = fb.query('(eq what "latest-assessment")').each.to_a
    assert_equal(1, summaries.size)
    assert_equal([source.text], summaries.first['text'])
    assert_equal(1, summaries.first.total)
  end

  def test_repairs_a_summary_with_an_extra_stale_text_value
    fb = Factbase.new
    source = fb.insert
    source.what = 'assessment'
    source.when = Time.utc(2024, 7, 1)
    source.text = 'Published'
    options = { 'today' => '2024-07-02T00:00:00Z' }
    load_it('latest-assessment', fb, options)
    summary = fb.query('(eq what "latest-assessment")')
    summary.each.first.text = 'Obsolete'
    assert_equal(%w[Published Obsolete], summary.each.first['text'])
    load_it('latest-assessment', fb, options)
    assert_equal([source.text], summary.each.first['text'])
    assert_equal([1], summary.each.first['total'])
    assert_equal([source.when], summary.each.first['when'])
  end

  def test_refresh_keeps_the_source_assessment_sharing_the_summary_id
    fb = Factbase.new
    source = fb.insert
    source._id = 7
    source.what = 'assessment'
    source.when = Time.utc(2024, 6, 10)
    source.text = 'Release completed.'
    stale = fb.insert
    stale._id = 7
    stale.what = 'latest-assessment'
    stale.text = 'Waiting for release.'
    before = fb.export
    loog = Loog::Buffer.new
    load_it('latest-assessment', fb, { 'today' => '2024-06-15T00:00:00Z' }, loog)
    assert_equal(before, fb.export)
    assert_includes(loog.to_s, 'a summary ID is shared')
  end
end
