# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

ids = Fbe.fb.query('(exists repository)').each.lazy.flat_map { |f| f['repository'] }.uniq.to_a
ids.select! do |id|
  valid = id.is_a?(Integer) && id.positive?
  $loog.warn("Skipping invalid repository ID #{id.inspect}, expected a positive integer") unless valid
  valid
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
    details = transaction.query(
      Factbase::Term.new(
        :and,
        [
          Factbase::Term.new(:eq, [:what, 'repo-details']),
          Factbase::Term.new(:eq, [:repository, id])
        ]
      )
    )
    rows = details.each.to_a
    counts = rows.filter_map { |f| f['_id']&.first }.tally
    shared =
      counts.any? do |uid, count|
        fb.query(Factbase::Term.new(:eq, [:_id, uid])).each.take(count + 1).size > count
      end
    if shared
      raise "Cannot remove private details for repository #{id} because the fact ID is shared" if json[:private]
      $loog.warn('Skipping refresh because a repository details ID is shared with other facts')
      next
    end
    rows.each_with_index { |f, i| f.retiring = i } if rows.size > 1
    details.delete!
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
