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
  stamp = assessments.map { |assessment| assessment['when'].min }.max
  latest = assessments.select { |assessment| assessment['when'].min == stamp }
  current = summaries.each.to_a
  if current.one?
    recorded = current.first
    matches = recorded['when'] == [stamp] && recorded['total'] == [assessments.size]
    next if matches && latest.any? { |assessment| recorded['text'] == [assessment.text] }
  end
  summaries.delete!
  next if latest.empty?
  f = fb.insert
  f.what = 'latest-assessment'
  f.text = latest.map(&:text).max_by(&:to_s)
  f.when = stamp
  f.total = assessments.size
end
