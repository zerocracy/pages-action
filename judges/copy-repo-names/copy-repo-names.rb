# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

sources = Fbe.fb.query('(and (exists repository) (not (eq what "repo-details")))')
ids = sources.each.lazy.flat_map { |fact| fact['repository'] }.to_set
cached = Fbe.fb.query('(and (eq what "repo-details") (exists repository))').each.to_a
cached.each do |fact|
  next if fact['repository'].any? { |id| ids.include?(id) }
  Fbe.fb.query("(eq _id #{fact._id})").delete!
end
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
  Fbe.fb.query(
    Factbase::Term.new(
      :and,
      [
        Factbase::Term.new(:eq, [:what, 'repo-details']),
        Factbase::Term.new(:eq, [:repository, id])
      ]
    )
  ).delete!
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
