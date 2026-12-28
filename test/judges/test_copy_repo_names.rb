# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase'
require 'factbase/rules'
require 'fbe/fb'
require 'fbe/octo'
require_relative '../test__helper'
require 'webmock/minitest'

class TestCopyRepoNames < Minitest::Test
  def test_retains_the_previous_details_when_a_replacement_write_fails
    fb = Factbase.new
    [12_345, 67_890].each do |id|
      fb.insert.repository = id
      previous = fb.insert
      previous._id = id
      previous._job = 19
      previous.what = 'repo-details'
      previous.repository = id
      previous.repository_name = "sample/previous-#{id}"
      previous.stars = 8
    end
    second = fb.query('(and (eq what "repo-details") (eq repository 67890))')
    before = second.each.first.to_s
    guarded = Factbase::Rules.new(fb, '(not (and (eq repository 67890) (eq repository_name "yegor256/test")))')
    options = { 'testing' => true, 'job_id' => '20' }
    error = assert_raises(ArgumentError) { load_it('copy-repo-names', guarded, options) }
    assert_includes(error.message, "doesn't match")
    first = fb.query('(and (eq what "repo-details") (eq repository 12345))')
    assert_equal([['yegor256/test', 20]], first.each.map { |record| [record.repository_name, record._job] })
    assert_equal([before], second.each.map(&:to_s))
    load_it('copy-repo-names', fb, options)
    assert_equal(['yegor256/test'], second.each.map(&:repository_name))
  end

  def test_copies_each_repository_referenced_by_one_fact
    fb = Factbase.new
    fact = fb.insert
    fact.what = 'award'
    fact.repository = 12_345
    fact.repository = 67_890
    fb.insert.repository = 12_345
    load_it('copy-repo-names', fb, 'testing' => true)
    ids = fb.query('(eq what "repo-details")').each.map(&:repository)
    assert_equal([12_345, 67_890], ids.sort)
  end

  def test_skips_invalid_repository_ids_without_losing_the_valid_ones
    fb = Factbase.new
    invalid = ['missing-owner', 'acme/project', 0, -1]
    [111, *invalid, 222].each do |id|
      fact = fb.insert
      fact.where = 'github'
      fact.repository = id
    end
    log = Loog::Buffer.new(level: Logger::WARN)
    load_it('copy-repo-names', fb, { 'testing' => true }, log)
    ids = fb.query('(eq what "repo-details")').each.map(&:repository)
    assert_equal([111, 222], ids.sort)
    invalid.each { |id| assert_includes(log.to_s, id.inspect) }
  end

  def test_keeps_the_origin_of_a_repository_when_the_fetched_metadata_is_identical
    fb = Factbase.new
    fb.insert.repository = 12_345
    details = fb.query('(and (eq what "repo-details") (eq where "github"))')
    payload = {
      full_name: 'yegor256/test', description: 'sample', stargazers_count: 1, forks_count: 2,
      language: 'Ruby', open_issues_count: 3, updated_at: Time.utc(2024, 1, 1)
    }
    client = Object.new
    calls = []
    client.define_singleton_method(:repository) do |id|
      calls << id
      payload
    end
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    load_it('copy-repo-names', fb, 'job_id' => '41')
    original = details.each.first
    origin = [original._id, original._time, original._job]
    assert_equal(41, original._job)
    foreign = fb.insert
    foreign.what = 'repo-details'
    foreign.where = 'gitlab'
    foreign.repository = 12_345
    foreign.repository_name = 'other/service'
    foreign._job = 19
    elsewhere = fb.insert
    elsewhere.where = 'gitlab'
    elsewhere.repository = 98_765
    load_it('copy-repo-names', fb, 'job_id' => '42')
    external = fb.query('(and (eq what "repo-details") (eq where "gitlab"))')
    assert_equal(['other/service'], external.each.map(&:repository_name))
    assert_equal([origin], details.each.map { |f| [f._id, f._time, f._job] })
    duplicate = fb.insert
    duplicate.what = 'repo-details'
    duplicate.repository = 12_345
    duplicate.repository_name = 'old/copy'
    load_it('copy-repo-names', fb, 'job_id' => '43')
    assert_equal(['yegor256/test'], details.each.map(&:repository_name))
    assert_empty(fb.query('(and (eq what "repo-details") (absent where))').each.to_a)
    payload[:stargazers_count] = 9
    load_it('copy-repo-names', fb, 'job_id' => '44')
    assert_equal([[44, 9]], details.each.map { |f| [f._job, f.stars] })
    payload[:private] = true
    load_it('copy-repo-names', fb, 'job_id' => '45')
    assert_empty(details.each.to_a)
    assert_equal([['other/service', 19]], external.each.map { |f| [f.repository_name, f._job] })
    assert_equal([12_345] * 5, calls)
  ensure
    Fbe.define_singleton_method(:octo, orig)
  end

  def test_refreshes_existing_repository_details
    fb = Factbase.new
    award = fb.insert
    award.what = 'award'
    award.repository = 12_345
    responses = [
      {
        full_name: 'yegor256/test', description: 'first', stargazers_count: 1,
        forks_count: 2, language: 'Ruby', open_issues_count: 3, updated_at: '2024-01-01T00:00:00Z'
      },
      {
        full_name: 'yegor256/test', description: 'second', stargazers_count: 9,
        forks_count: 8, language: 'Crystal', open_issues_count: 7, updated_at: '2024-01-02T00:00:00Z'
      }
    ]
    client = Object.new
    client.define_singleton_method(:repository) { |_id| responses.shift }
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb)
      load_it('copy-repo-names', fb)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    details = fb.query('(eq what "repo-details")').each.to_a
    assert_equal(1, details.length, fb.to_json)
    assert_equal('second', details.first.description, fb.to_json)
    assert_equal(9, details.first.stars, fb.to_json)
    assert_equal(8, details.first.forks, fb.to_json)
    assert_equal('Crystal', details.first.language, fb.to_json)
    assert_equal(7, details.first.open_issues, fb.to_json)
    assert_equal('2024-01-02T00:00:00Z', details.first.updated_at, fb.to_json)
  end

  def test_keeps_details_fetched_before_quota_runs_out
    fb = Factbase.new
    [111, 222].each do |id|
      award = fb.insert
      award.what = 'award'
      award.repository = id
    end
    client = Object.new
    client.define_singleton_method(:repository) do |id|
      raise(Fbe::OffQuota, 'no quota') if id == 222
      {
        full_name: 'yegor256/first', description: 'first', stargazers_count: 5,
        forks_count: 1, language: 'Ruby', open_issues_count: 0, updated_at: '2024-01-01T00:00:00Z'
      }
    end
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    details = fb.query('(eq what "repo-details")').each.to_a
    assert_equal([111], details.map(&:repository), fb.to_json)
    assert_equal('yegor256/first', details.first.repository_name, fb.to_json)
  end

  def test_stops_the_scan_after_a_secondary_rate_limit
    assert_stops_on_limit(403)
  end

  def test_stops_the_scan_after_a_too_many_requests_status
    assert_stops_on_limit(429)
  end

  def test_keeps_scanning_after_a_repository_specific_forbidden_response
    fb = Factbase.new
    [222, 333].each { |id| fb.insert.repository = id }
    stub_github('https://api.github.com/rate_limit', body: { rate: { limit: 5000, remaining: 4000 } })
    stub_github('https://api.github.com/repositories/222', status: 403, body: { message: 'Resource not accessible' })
    stub_github('https://api.github.com/repositories/333', body: { full_name: 'acme/later' })
    load_it('copy-repo-names', fb)
    assert_equal(['acme/later'], fb.query('(eq what "repo-details")').each.map(&:repository_name))
  end

  def test_skips_private_repository
    fb = Factbase.new
    award = fb.insert
    award.what = 'award'
    award.repository = 777
    stale = fb.insert
    stale.what = 'repo-details'
    stale.repository = 777
    stale.repository_name = 'acme/secret-plans'
    client = Object.new
    client.define_singleton_method(:repository) do |_id|
      {
        full_name: 'acme/secret-plans', description: 'Internal payroll engine', private: true,
        stargazers_count: 0, forks_count: 0, language: 'Ruby', open_issues_count: 0,
        updated_at: '2024-01-01T00:00:00Z'
      }
    end
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    assert_empty(fb.query('(eq what "repo-details")').each.to_a, fb.to_json)
  end

  def test_warns_about_a_repository_that_fails
    fb = Factbase.new
    broken = fb.insert
    broken.what = 'award'
    broken.repository = 404_123
    ok = fb.insert
    ok.what = 'award'
    ok.repository = 12_345
    error = Octokit::NotFound.new(
      status: 404, method: 'GET', url: 'https://api.github.com/repos/404123', body: 'Not Found'
    )
    client = Object.new
    client.define_singleton_method(:repository) do |id|
      raise(error) if id == 404_123
      {
        full_name: 'yegor256/test', description: 'first', stargazers_count: 1,
        forks_count: 2, language: 'Ruby', open_issues_count: 3, updated_at: '2024-01-01T00:00:00Z'
      }
    end
    warnings = []
    logger = Object.new
    logger.define_singleton_method(:debug) { |_msg| nil }
    logger.define_singleton_method(:warn) { |msg| warnings << msg }
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb, {}, logger)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    assert_equal(["Can't fetch repository #404123: Octokit::NotFound: #{error.message}"], warnings, fb.to_json)
    details = fb.query('(eq what "repo-details")').each.to_a
    assert_equal([12_345], details.map(&:repository), fb.to_json)
  end

  def test_warns_about_unrefreshed_repositories_off_quota
    fb = Factbase.new
    ok = fb.insert
    ok.what = 'award'
    ok.repository = 12_345
    off = fb.insert
    off.what = 'award'
    off.repository = 23_456
    client = Object.new
    client.define_singleton_method(:repository) do |id|
      raise(Fbe::OffQuota, 'off quota') if id == 23_456
      {
        full_name: 'yegor256/test', description: 'first', stargazers_count: 1,
        forks_count: 2, language: 'Ruby', open_issues_count: 3, updated_at: '2024-01-01T00:00:00Z'
      }
    end
    warnings = []
    logger = Object.new
    logger.define_singleton_method(:debug) { |_msg| nil }
    logger.define_singleton_method(:warn) { |msg| warnings << msg }
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb, {}, logger)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    assert_equal(
      ["Can't fetch repository #23456: Fbe::OffQuota: off quota, 1 repositories left unrefreshed"],
      warnings, fb.to_json
    )
    details = fb.query('(eq what "repo-details")').each.to_a
    assert_equal([12_345], details.map(&:repository), fb.to_json)
  end

  def test_defaults_nil_counts_and_skips_missing_updated_at
    fb = Factbase.new
    award = fb.insert
    award.what = 'award'
    award.repository = 555
    client = Object.new
    client.define_singleton_method(:repository) do |_id|
      {
        full_name: 'acme/minimal', description: nil, private: false,
        stargazers_count: nil, forks_count: nil, language: nil,
        open_issues_count: nil, updated_at: nil
      }
    end
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb, 'job_id' => '41')
      first = fb.query('(eq what "repo-details")').each.first
      assert_equal(41, first._job)
      load_it('copy-repo-names', fb, 'job_id' => '42')
      assert_equal(41, fb.query('(eq what "repo-details")').each.first._job)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    details = fb.query('(eq what "repo-details")').each.to_a
    assert_equal(1, details.length, fb.to_json)
    assert_equal('acme/minimal', details.first.repository_name)
    assert_equal(0, details.first.stars)
    assert_equal(0, details.first.forks)
    assert_equal(0, details.first.open_issues)
    assert_nil(details.first['updated_at'])
  end

  def test_skips_repository_without_full_name
    fb = Factbase.new
    award = fb.insert
    award.what = 'award'
    award.repository = 666
    client = Object.new
    client.define_singleton_method(:repository) { |_id| { full_name: nil, private: false } }
    orig = Fbe.method(:octo)
    Fbe.define_singleton_method(:octo) { client }
    begin
      load_it('copy-repo-names', fb)
    ensure
      Fbe.define_singleton_method(:octo, orig)
    end
    assert_empty(fb.query('(eq what "repo-details")').each.to_a, fb.to_json)
  end

  private

  def assert_stops_on_limit(status)
    fb = Factbase.new
    [111, 222, 333].each { |id| fb.insert.repository = id }
    cached = fb.insert
    cached.what = 'repo-details'
    cached.repository = 333
    cached.repository_name = 'acme/cached'
    stub_github('https://api.github.com/rate_limit', body: { rate: { limit: 5000, remaining: 4000 } })
    stub_github('https://api.github.com/repositories/111', body: { full_name: 'acme/first' })
    limited = stub_github(
      'https://api.github.com/repositories/222', status:, body: { message: 'You have exceeded a secondary rate limit.' }
    )
    later = stub_github('https://api.github.com/repositories/333', body: { full_name: 'acme/later' })
    load_it('copy-repo-names', fb)
    assert_requested(limited, at_least_times: 1)
    assert_not_requested(later)
    assert_equal(%w[acme/cached acme/first], fb.query('(eq what "repo-details")').each.map(&:repository_name).sort)
  end
end
