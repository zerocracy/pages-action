# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

ids = Fbe.fb.query('(exists repository)').each.lazy.flat_map { |f| f['repository'] }.uniq.to_a
return if ids.empty?

repos =
  ids.each_with_object({}) do |id, h|
    h[id] = Fbe.octo.repository(id)
  rescue Fbe::OffQuota => e
    $loog.warn(
      "Can't fetch repository ##{id}: #{e.class}: #{e.message}, #{ids.size - h.size} repositories left unrefreshed"
    )
    break h
  rescue Octokit::Error, Faraday::Error => e
    $loog.warn("Can't fetch repository ##{id}: #{e.class}: #{e.message}")
    next
  end

repos.each do |id, json|
  details = Fbe.fb.query(
    Factbase::Term.new(
      :and,
      [
        Factbase::Term.new(:eq, [:what, 'repo-details']),
        Factbase::Term.new(:eq, [:repository, id])
      ]
    )
  )
  counts = details.each.filter_map { |f| f['_id']&.first }.tally
  shared =
    counts.any? do |uid, count|
      Fbe.fb.query(Factbase::Term.new(:eq, [:_id, uid])).each.take(count + 1).size > count
    end
  if shared
    $loog.warn('Skipping refresh because a repository details ID is shared with other facts')
    next
  end
  details.delete!
  next if json[:private] || json[:full_name].nil? || json[:full_name].empty?
  d = Fbe.fb.insert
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
