# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

today = Time.parse($options.today) unless $options.today.nil?
names =
  Fbe.fb.query(
    '(and
      (eq what "who-has-name")
      (exists who)
      (exists name))'
  ).each.filter_map do |f|
    next unless f['who'].one?
    next if today && f['when'] && f['when'].min > today
    login = f['name'].find { |value| value.to_s.match?(/[^[:space:]\x00]/) }
    login = login.strip if login.is_a?(String)
    [f, login] unless login.nil?
  end.sort_by do |f, login|
    stamp = f['when']&.min
    [stamp.nil? ? 0 : 1, stamp || Time.at(0), login]
  end.to_h { |f, login| [f.who.to_s, login] }

Fbe.fb.query(
  '(and
    (not (eq what "who-has-name"))
    (or (exists award) (eq what "reconciliation"))
    (exists who)
    (or (and (absent award) (absent when)) (and (one when) (eq "Time" (type when))))
    (or (absent _time) (and (one _time) (eq "Time" (type _time))))
    (not (exists who_name)))'
).each do |f|
  next unless f['who'].one? && f.who.is_a?(Integer) && f.who.positive?
  n = names[f.who.to_s]
  next if n.nil?
  f.who_name = n
end
