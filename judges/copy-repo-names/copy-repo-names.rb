# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

sources = Fbe.fb.query('(and (exists repository) (not (eq what "repo-details")))')
ids = sources.each.lazy.flat_map { |fact| fact['repository'] }.to_set
ids.select! do |id|
  valid = id.is_a?(Integer) && id.positive?
  $loog.warn("Skipping invalid repository ID #{id.inspect}, expected a positive integer") unless valid
  valid
end
live = ids.map { |id| "(eq repository #{id})" }.join(' ')
expired = Fbe.fb.query("(and (eq what 'repo-details') (exists repository) (not (or (never) #{live})))")
unless expired.each.first.nil?
  counts = Fbe.fb.query('(exists _id)').each.map { |row| row['_id'].first }.tally
  if expired.each.any? { |row| row['_id'] && counts.fetch(row['_id'].first) > 1 }
    $loog.warn('Skipping repository cleanup because imported facts share an ID')
  else
    expired.delete!
  end
end
return if ids.empty?

repos =
  ids.each_with_object({}) do |id, h|
    h[id] = Fbe.octo.repository(id)
  rescue Fbe::OffQuota, Octokit::Error, Faraday::Error => e
    message = "Can't fetch repository ##{id}: #{e.class}: #{e.message}"
    limited = e.is_a?(Fbe::OffQuota) || Octokit::RATE_LIMITED_ERRORS.include?(e.class)
    if limited || (e.instance_of?(Octokit::ClientError) && e.response_status == 429)
      $loog.warn("#{message}, #{ids.size - h.size} repositories left unrefreshed")
      break h
    end
    $loog.warn(message)
  end

repos.each do |id, json|
  $fb.txn do |transaction|
    fb = Fbe.fb(fb: transaction, global: {})
    fb.query(
      Factbase::Term.new(
        :and,
        [
          Factbase::Term.new(:eq, [:what, 'repo-details']),
          Factbase::Term.new(:eq, [:repository, id])
        ]
      )
    ).delete!
    next if json[:private] || json[:full_name].nil? || json[:full_name].empty?
    d = fb.insert
    d.what = 'repo-details'
    d.where = 'github'
    d.repository = id
    d.repository_name = json[:full_name]
    d.description = json[:description] unless json[:description].nil? || json[:description].empty?
    d.stars = json[:stargazers_count] || 0
    d.forks = json[:forks_count] || 0
    d.language = json[:language] unless json[:language].nil? || json[:language].empty?
    d.open_issues = json[:open_issues_count] || 0
    d.updated_at = json[:updated_at] unless json[:updated_at].nil? || json[:updated_at].to_s.empty?
  end
end
