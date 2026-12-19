# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'time'

def moment(stamp)
  return stamp if stamp.is_a?(Time)
  return unless stamp.is_a?(String)
  Time.iso8601(stamp.match?(/(Z|[+-]\d{2}:\d{2})\z/) ? stamp : "#{stamp}Z")
rescue ArgumentError
  nil
end

names =
  Fbe.fb.query(
    '(and
      (eq what "who-has-name")
      (exists who)
      (exists name))'
  ).each.filter_map do |f|
    login = f['name'].find { |value| !value.to_s.strip.empty? }
    [f, login] unless login.nil?
  end.sort_by do |f, login|
    stamp = f['when']&.filter_map { |value| moment(value) }&.min
    [stamp.nil? ? 0 : 1, stamp || Time.at(0), login]
  end.to_h { |f, login| [f.who, login] }

Fbe.fb.query(
  '(and
    (not (eq what "who-has-name"))
    (or (exists award) (eq what "reconciliation"))
    (exists who)
    (not (exists who_name)))'
).each do |f|
  n = names[f.who]
  next if n.nil?
  f.who_name = n
end
