# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'open3'
require_relative '../test__helper'

class TestOutdated < Minitest::Test
  def test_counts_a_complete_utc_month_for_viewers_west_of_utc
    assert_equal('one month ago', relative('2026-01-31T00:00:00Z', '2026-02-28T00:00:00Z', 'America/Los_Angeles'))
  end

  def test_writes_relative_time_to_each_timestamp_element
    script = [
      'let writes = 0;',
      'const OriginalDate = Date;',
      'global.Date = class extends OriginalDate {',
      "  constructor(...args) { super(...(args.length ? args : ['2026-10-04T12:00:00Z'])); }",
      '};',
      'const elements = [',
      "  { datetime: '2026-10-02T12:00:00Z', text: 'first timestamp' },",
      "  { datetime: '2026-10-04T11:00:00Z', text: 'second timestamp' },",
      "  { datetime: '2026-10-04', text: '2026-10-04' },",
      "  { datetime: '2026-10-04T00:00:00Z', text: 'midnight update' },",
      "  { datetime: '2026-10-04T11:00:00.000', text: 'cached update' },",
      "  { datetime: '2026-10-04T12:00:00+01:00', text: 'explicit local offset' }",
      '];',
      'global.$ = (arg) => {',
      "  if (typeof arg === 'function') { return; }",
      "  if (arg === 'time.relative-time[datetime]') {",
      '    return { each: (callback) => elements.forEach((element, index) => callback(index, element)) };',
      '  }',
      '  return {',
      "    attr: (name) => name === 'datetime' ? arg.datetime : undefined,",
      '    text: (value) => {',
      '      if (value === undefined) { return arg.text; }',
      '      writes += 1; arg.text = value;',
      '    }',
      '  };',
      '};',
      File.read(File.join(__dir__, '../../js/outdated.js')),
      'updateTimeDisplay();',
      'updateTimeDisplay();',
      'process.stdout.write(JSON.stringify([elements.map(element => element.text), writes]));'
    ].join("\n")
    %w[UTC America/Los_Angeles Asia/Tokyo].each do |zone|
      out, status = Open3.capture2({ 'TZ' => zone }, 'node', '-e', script)
      assert_predicate(status, :success?, out)
      assert_equal(
        [['2 days ago', 'one hour ago', '2026-10-04', '12 hours ago', 'one hour ago', 'one hour ago'], 5],
        JSON.parse(out), zone
      )
    end
  end

  def test_counts_a_month_that_ends_on_the_last_day_of_a_shorter_month
    {
      '2026-01-31T00:00:00Z' => '2026-02-28T00:00:00Z',
      '2026-03-31T00:00:00Z' => '2026-04-30T00:00:00Z'
    }.each do |start, finish|
      assert_equal('one month ago', relative(start, finish), "from #{start} to #{finish}")
    end
  end

  def test_keeps_counting_days_before_the_month_is_over
    assert_equal('27 days ago', relative('2026-01-31T00:00:00Z', '2026-02-27T00:00:00Z'))
  end

  def test_keeps_counting_days_until_the_time_of_day_comes
    assert_equal('11 months ago', relative('2025-10-16T23:00:00Z', '2026-10-16T00:00:00Z'))
    assert_equal('one year ago', relative('2025-10-16T23:00:00Z', '2026-10-16T23:00:00Z'))
    assert_equal('30 days ago', relative('2026-01-15T23:00:00Z', '2026-02-15T00:00:00Z'))
    assert_equal('one month ago', relative('2026-01-15T23:00:00Z', '2026-02-15T23:00:00Z'))
  end

  def test_past_before_march_first_anniversary
    assert_equal('11 months ago', relative('2023-03-01T12:00:00Z', '2024-02-29T12:00:00Z'))
  end

  def test_future_before_march_first_anniversary
    assert_equal('in 11 months', relative('2024-02-29T12:00:00Z', '2023-03-01T12:00:00Z'))
  end

  def test_past_at_march_first_anniversary
    assert_equal('one year ago', relative('2023-03-01T12:00:00Z', '2024-03-01T12:00:00Z'))
  end

  def test_future_at_march_first_anniversary
    assert_equal('in one year', relative('2024-03-01T12:00:00Z', '2023-03-01T12:00:00Z'))
  end

  def test_past_before_february_28_anniversary
    assert_equal('11 months ago', relative('2024-02-29T23:59:59Z', '2025-02-28T23:59:58Z'))
  end

  def test_future_before_february_28_anniversary
    assert_equal('in 11 months', relative('2025-02-28T23:59:58Z', '2024-02-29T23:59:59Z'))
  end

  def test_past_at_february_28_anniversary
    assert_equal('one year ago', relative('2024-02-29T23:59:59Z', '2025-02-28T23:59:59Z'))
  end

  def test_future_at_february_28_anniversary
    assert_equal('in one year', relative('2025-02-28T23:59:59Z', '2024-02-29T23:59:59Z'))
  end

  def test_past_before_next_leap_day_anniversary
    assert_equal('3 years ago', relative('2024-02-29T06:30:00Z', '2028-02-28T06:30:00Z'))
  end

  def test_future_before_next_leap_day_anniversary
    assert_equal('in 3 years', relative('2028-02-28T06:30:00Z', '2024-02-29T06:30:00Z'))
  end

  def test_past_at_next_leap_day_anniversary
    assert_equal('4 years ago', relative('2024-02-29T06:30:00Z', '2028-02-29T06:30:00Z'))
  end

  def test_future_at_next_leap_day_anniversary
    assert_equal('in 4 years', relative('2028-02-29T06:30:00Z', '2024-02-29T06:30:00Z'))
  end

  def test_shows_a_future_moment_as_a_future_interval
    assert_equal('in 2 days', relative('2026-10-06T12:00:00Z', '2026-10-04T12:00:00Z'))
    assert_equal('in one hour', relative('2026-10-04T13:00:00Z', '2026-10-04T12:00:00Z'))
    assert_equal('in one month', relative('2026-03-01T00:00:00Z', '2026-02-01T00:00:00Z'))
  end

  def test_keeps_a_moment_less_than_a_minute_away_as_just_now
    assert_equal('just now', relative('2026-10-04T12:00:30Z', '2026-10-04T12:00:00Z'))
  end

  def test_counts_minutes_within_the_first_hour
    assert_equal('one minute ago', relative('2026-10-04T12:00:00Z', '2026-10-04T12:01:00Z'))
    assert_equal('5 minutes ago', relative('2026-10-04T12:00:00Z', '2026-10-04T12:05:00Z'))
    assert_equal('59 minutes ago', relative('2026-10-04T12:00:00Z', '2026-10-04T12:59:00Z'))
  end

  def test_shows_a_moment_minutes_ahead_in_minutes
    assert_equal('in 5 minutes', relative('2026-10-04T12:05:00Z', '2026-10-04T12:00:00Z'))
    assert_equal(
      'in 59 minutes', relative('2026-10-04T12:59:00Z', '2026-10-04T12:00:00Z'),
      'a moment just under an hour ahead must read in minutes'
    )
  end

  def test_shows_one_minute_ahead_as_a_single_minute
    assert_equal(
      'in one minute', relative('2026-10-04T12:01:00Z', '2026-10-04T12:00:00Z'),
      'a moment one minute ahead must not read as just now'
    )
  end

  def test_switches_from_minutes_to_hours_at_sixty_minutes
    assert_equal(
      'one hour ago', relative('2026-10-04T12:00:00Z', '2026-10-04T13:00:00Z'),
      'sixty minutes must read as one hour'
    )
    assert_equal(
      '59 minutes ago', relative('2026-10-04T12:00:00Z', '2026-10-04T12:59:59Z'),
      'a moment just under an hour must still read in minutes'
    )
  end

  def test_warns_once_when_an_open_page_becomes_outdated
    clock = <<~JS
      const date = '2026-10-04T12:00:00Z';
      let now = Date.parse('2026-10-05T11:59:30Z');
      Date.now = () => now;
      const warnings = [];
      let tick;
      global.setInterval = (fn, ms) => { tick = () => { now += ms; fn(); }; };
      global.$ = (s) => {
        if (typeof s === 'function') { return s(); }
        if (s === 'footer') { return { prepend: (msg) => warnings.push(msg) }; }
        if (s === '#page-outdated-warning') { return { length: warnings.length, text: () => {} }; }
        return { attr: () => date, each: () => {} };
      };
    JS
    script = [
      clock,
      File.read(File.join(__dir__, '../../js/outdated.js')),
      'const counts = [warnings.length];',
      'tick(); counts.push(warnings.length);',
      'tick(); counts.push(warnings.length);',
      'process.stdout.write(JSON.stringify(counts));'
    ].join("\n")
    out, status = Open3.capture2({ 'TZ' => 'UTC' }, 'node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal([0, 1, 1], JSON.parse(out))
  end

  def test_tells_the_age_of_an_outdated_page_in_relative_time
    script = [
      "let message = ''; global.$ = (s) => (s === 'footer' ? { prepend: (m) => { message = m; } } : " \
      '{ attr: () => new Date(Date.now() - (7 * 24 * 3600 * 1000)).toISOString(), length: 0 });',
      File.read(File.join(__dir__, '../../js/outdated.js')),
      'displayOutdatedWarning(); process.stdout.write(message);'
    ].join("\n")
    out, status = Open3.capture2({ 'TZ' => 'UTC' }, 'node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_includes(out, 'This page was generated 7 days ago.', out)
  end

  def test_warns_about_a_page_older_than_a_day
    calls = warn_about(((24 * 60) + 30) * 60, 0)
    assert_equal(1, calls.size, calls)
    assert_includes(calls.first, 'prepend: <p id="page-outdated-warning"', calls)
    assert_includes(calls.first, 'The information is most probably outdated.', calls)
  end

  def test_removes_the_warning_from_a_page_younger_than_a_day
    assert_equal(['remove'], warn_about(23 * 60 * 60, 1))
  end

  private

  def relative(start, finish, zone = 'UTC')
    script = [
      'global.$ = () => {};',
      File.read(File.join(__dir__, '../../js/outdated.js')),
      "const s = new Date('#{start}');",
      "process.stdout.write(formatRelativeTime(new Date('#{finish}') - s, s));"
    ].join("\n")
    out, status = Open3.capture2({ 'TZ' => zone }, 'node', '-e', script)
    assert_predicate(status, :success?, out)
    out
  end

  def warn_about(age, warnings)
    script = [
      'const calls = [];',
      'global.$ = (s) => {',
      "  if (s === '#generated-time') {",
      "    return { attr: () => new Date(Date.now() - #{age * 1000}).toISOString() };",
      '  }',
      "  if (s === '#page-outdated-warning') {",
      "    return { length: #{warnings}, text: (t) => calls.push(`text: ${t}`), remove: () => calls.push('remove') };",
      '  }',
      "  if (s === 'footer') {",
      '    return { prepend: (h) => calls.push(`prepend: ${h}`) };',
      '  }',
      '  return {};',
      '};',
      File.read(File.join(__dir__, '../../js/outdated.js')),
      'displayOutdatedWarning();',
      'process.stdout.write(JSON.stringify(calls));'
    ].join("\n")
    out, status = Open3.capture2({ 'TZ' => 'UTC' }, 'node', '-e', script)
    assert_predicate(status, :success?, out)
    JSON.parse(out)
  end
end
