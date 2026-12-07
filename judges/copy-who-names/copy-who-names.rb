# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'

targets = Fbe.fb.query(
  '(and
    (not (eq what "who-has-name"))
    (or (exists award) (eq what "reconciliation"))
    (exists who)
    (not (exists who_name)))'
).each.to_a
return if targets.empty?

names =
  Fbe.fb.query(
    '(and
      (eq what "who-has-name")
      (exists who)
      (exists name))'
  ).each.to_a.reject { |f| f.name.to_s.strip.empty? }.sort_by do |f|
    stamp = f['when']&.min
    [stamp.nil? ? 0 : 1, stamp || Time.at(0), f.name]
  end.to_h { |f| [f.who, f.name] }

targets.each do |f|
  n = names[f.who]
  next if n.nil?
  f.who_name = n
end
