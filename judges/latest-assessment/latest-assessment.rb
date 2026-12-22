# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

def moment(stamp)
  return stamp if stamp.is_a?(Time)
  raise(ArgumentError, 'Assessment date must be a time or an ISO timestamp') unless stamp.is_a?(String)
  Time.iso8601(stamp.match?(/(Z|[+-]\d{2}:\d{2})\z/) ? stamp : "#{stamp}Z").utc
end

$fb.txn do |transaction|
  fb = Fbe.fb(fb: transaction, global: {})
  today = $options.today.nil? ? Time.now : Time.parse($options.today)
  assessments =
    fb.query('(and (eq what "assessment") (exists text) (exists when))').each.filter_map do |a|
      time = a['when'].map { |stamp| moment(stamp) }.min
      [a, time] if time <= today && !a.text.to_s.strip.empty?
    end
  summaries = fb.query('(eq what "latest-assessment")')
  latest, stamp = assessments.max_by(&:last)
  current = summaries.each.to_a
  if latest && current.one?
    expected = { 'text' => latest.text, 'when' => stamp, 'total' => assessments.size }
    next if expected.all? { |key, value| current.first[key] == [value] }
  end
  if summaries.delete! != current.size
    $loog.warn('Skipping assessment refresh because a summary ID is shared with other facts')
    raise(Factbase::Rollback)
  end
  next unless latest
  f = fb.insert
  f.what = 'latest-assessment'
  f.text = latest.text
  f.when = stamp
  f.total = assessments.size
end
