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
  details = Fbe.fb.query("(and (eq what \"repo-details\") (eq repository #{id.inspect}) #{github})")
  if json[:private]
    details.delete!
    next
  end
  fields = {
    'where' => 'github', 'repository' => id, 'repository_name' => json[:full_name],
    'description' => json[:description].to_s, 'stars' => json[:stargazers_count], 'forks' => json[:forks_count],
    'language' => json[:language].to_s, 'open_issues' => json[:open_issues_count], 'updated_at' => json[:updated_at]
  }
  current = details.each.to_a
  next if current.one? && fields.all? { |key, value| current.first[key] == [value] }
  details.delete!
  d = Fbe.fb.insert
  d.what = 'repo-details'
  fields.each { |key, value| d.send(:"#{key}=", value) }
end
