# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/syntax'
require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

github = '(or (absent where) (and (eq where "github") (not (lt where "github")) (not (gt where "github"))))'
ids = Fbe.fb.query("(and (exists repository) #{github})").each.lazy.flat_map { |f| f['repository'] }.uniq.to_a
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
        Factbase::Term.new(:eq, [:repository, id]),
        Factbase::Syntax.new(github).to_term
      ]
    )
  )
  if json[:private] || json[:full_name].nil? || json[:full_name].empty?
    details.delete!
    next
  end
  fields = {
    'where' => 'github', 'repository' => id, 'repository_name' => json[:full_name],
    'stars' => json[:stargazers_count] || 0, 'forks' => json[:forks_count] || 0,
    'open_issues' => json[:open_issues_count] || 0
  }
  %w[description language updated_at].each do |key|
    value = json[key.to_sym]
    fields[key] = value unless value.nil? || value.to_s.empty?
  end
  current = details.each.to_a
  if current.one? && fields.all? { |key, value| current.first[key] == [value] }
    next if (%w[description language updated_at] - fields.keys).all? { |key| current.first[key].nil? }
  end
  details.delete!
  d = Fbe.fb.insert
  d.what = 'repo-details'
  fields.each { |key, value| d.send(:"#{key}=", value) }
end
