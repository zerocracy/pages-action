# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/octo'

github = '(or (absent where) (and (eq where "github") (not (lt where "github")) (not (gt where "github"))))'
ids = Fbe.fb.query("(and (exists repository) #{github})").each.flat_map { |f| f['repository'] }.uniq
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
  Fbe.fb.query("(and (eq what \"repo-details\") (eq repository #{id.inspect}) #{github})").delete!
  next if json[:private]
  d = Fbe.fb.insert
  d.what = 'repo-details'
  d.where = 'github'
  d.repository = id
  d.repository_name = json[:full_name]
  d.description = json[:description].to_s
  d.stars = json[:stargazers_count]
  d.forks = json[:forks_count]
  d.language = json[:language].to_s
  d.open_issues = json[:open_issues_count]
  d.updated_at = json[:updated_at]
end
