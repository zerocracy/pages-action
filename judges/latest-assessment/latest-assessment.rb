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
      text = a['text'].find { |value| !value.to_s.strip.empty? }
      [stamp, text] unless text.nil?
    end
  fb.query('(eq what "latest-assessment")').delete!
  next if assessments.empty?
  stamp, text = assessments.max_by(&:first)
  f = fb.insert
  f.what = 'latest-assessment'
  f.text = text
  f.when = stamp
  f.total = assessments.size
end
