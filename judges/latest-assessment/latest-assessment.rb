# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

Fbe.fb.txn do |fb|
  today = $options.today.nil? ? Time.now : Time.parse($options.today)
  assessments =
    fb.query('(and (eq what "assessment") (exists text) (exists when))').each.to_a.select do |a|
      a['when'].min <= today && !a.text.to_s.strip.empty?
    end
  summaries = fb.query('(eq what "latest-assessment")')
  latest = assessments.max_by { |assessment| assessment['when'].min }
  current = summaries.each.to_a
  if latest && current.one?
    expected = { 'text' => latest.text, 'when' => latest['when'].min, 'total' => assessments.size }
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
  f.when = latest['when'].min
  f.total = assessments.size
end
