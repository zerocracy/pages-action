# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/syntax'
require 'factbase/term'
require 'fbe/fb'
require 'fbe/octo'

github = '(or (absent where) (and (eq where "github") (not (lt where "github")) (not (gt where "github"))))'
ids = Fbe.fb.query("(and (exists repository) #{github})").each.lazy.flat_map { |f| f['repository'] }.uniq.to_a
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

optional = %w[description language updated_at]
repos.each do |id, json|
  $fb.txn do |transaction|
    fb = Fbe.fb(fb: transaction, global: {})
    details = fb.query(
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
    optional.each do |key|
      value = json[key.to_sym]
      fields[key] = value unless value.nil? || value.to_s.empty?
    end
    current = details.each.to_a
    properties = fields.keys | optional
    next if current.one? && properties.all? { |key| current.first[key] == (fields.key?(key) ? [fields[key]] : nil) }
    details.delete!
    d = fb.insert
    d.what = 'repo-details'
    fields.each { |key, value| d.send(:"#{key}=", value) }
  end
end
