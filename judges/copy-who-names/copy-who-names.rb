# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

targets = Fbe.fb.query(
  '(and
    (not (eq what "who-has-name"))
    (or (exists award) (eq what "reconciliation"))
    (exists who)
    (not (exists who_name)))'
).each.to_a
return if targets.empty?

today = Time.parse($options.today) unless $options.today.nil?
names =
  Fbe.fb.query(
    '(and
      (eq what "who-has-name")
      (exists who)
      (exists name))'
  ).each.filter_map do |f|
    next if today && f['when'] && f['when'].min > today
    login = f['name'].find { |value| !value.to_s.strip.empty? }
    [f, login] unless login.nil?
  end.sort_by do |f, login|
    stamp = f['when']&.min
    [stamp.nil? ? 0 : 1, stamp || Time.at(0), login]
  end.to_h { |f, login| [f.who, login] }

targets.each do |f|
  n = names[f.who]
  next if n.nil?
  f.who_name = n
end
