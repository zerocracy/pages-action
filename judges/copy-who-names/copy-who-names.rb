# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

def moment(stamp)
  return stamp if stamp.is_a?(Time)
  return unless stamp.is_a?(String)
  Time.iso8601(stamp.match?(/(?:Z|[+-]\d{2}(?::?\d{2})?)\z/i) ? stamp : "#{stamp}Z")
rescue ArgumentError
  nil
end

today = Time.parse($options.today) unless $options.today.nil?
names =
  Fbe.fb.query(
    '(and
      (eq what "who-has-name")
      (exists who)
      (exists name))'
  ).each.filter_map do |f|
    stamp = f['when']&.filter_map { |value| moment(value) }&.min
    next if today && stamp && stamp > today
    login = f['name'].find { |value| value.to_s.match?(/[^[:space:]\x00]/) }
    login = login.strip if login.is_a?(String)
    [f.who, login, stamp] unless login.nil?
  end.sort_by do |_who, login, stamp|
    [stamp.nil? ? 0 : 1, stamp || Time.at(0), login]
  end.to_h { |who, login, _stamp| [who, login] }

Fbe.fb.query(
  '(and
    (not (eq what "who-has-name"))
    (or (exists award) (eq what "reconciliation"))
    (exists who)
    (or (and (absent award) (absent when)) (and (one when) (eq "Time" (type when))))
    (or (absent _time) (and (one _time) (eq "Time" (type _time))))
    (not (exists who_name)))'
).each do |f|
  n = names[f.who]
  next if n.nil?
  f.who_name = n
end
