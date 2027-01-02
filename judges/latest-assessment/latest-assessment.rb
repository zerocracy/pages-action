# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

Fbe.fb.txn do |fb|
  today = $options.today.nil? ? Time.now : Time.parse($options.today)
  assessments =
    fb.query('(and (eq what "assessment") (exists text) (exists when))').each.filter_map do |a|
      stamp = a['when'].min
      next if stamp > today
      text = a['text'].find { |value| value.to_s.match?(/[^[:space:]\x00]/) }
      [stamp, text] unless text.nil?
    end
  summaries = fb.query('(eq what "latest-assessment")')
  stamp = assessments.map(&:first).max
  latest = assessments.select { |time, _| time == stamp }.map(&:last)
  current = summaries.each.to_a
  if current.one?
    recorded = current.first
    matches = recorded['when'] == [stamp] && recorded['total'] == [assessments.size]
    next if matches && latest.any? { |text| recorded['text'] == [text] }
  end
  if summaries.delete! != current.size
    $loog.warn('Skipping assessment refresh because a summary ID is shared with other facts')
    raise(Factbase::Rollback)
  end
  next if latest.empty?
  f = fb.insert
  f.what = 'latest-assessment'
  f.text = latest.max_by(&:to_s)
  f.when = stamp
  f.total = assessments.size
end
