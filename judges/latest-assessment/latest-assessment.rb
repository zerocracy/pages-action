# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

Fbe.fb.txn do |fb|
  today = $options.today.nil? ? Time.now : Time.parse($options.today)
  assessments =
    fb.query(
      '(and (eq what "assessment") (exists text) (exists when) (absent stale) (absent tombstone))'
    ).each.filter_map do |a|
      stamp = a['when'].min
      next if stamp > today
      text = a['text'].find { |value| value.to_s.match?(/[^[:space:]\x00]/) }
      [stamp, text] unless text.nil?
    end
  summaries = fb.query('(eq what "latest-assessment")')
  latest = assessments.max_by(&:first)
  current = summaries.each.to_a
  if latest && current.one?
    expected = { 'text' => latest.last, 'when' => latest.first, 'total' => assessments.size }
    next if expected.all? { |key, value| current.first[key] == [value] }
  end
  if summaries.delete! != current.size
    $loog.warn('Skipping assessment refresh because a summary ID is shared with other facts')
    raise(Factbase::Rollback)
  end
  next unless latest
  stamp, text = latest
  f = fb.insert
  f.what = 'latest-assessment'
  f.text = text
  f.when = stamp
  f.total = assessments.size
end
