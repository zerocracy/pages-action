# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/delete'
require 'fbe/fb'

facts = Fbe.fb.query(
  "
  (and
    (eq what 'earned-value')
    (absent stale)
    (absent tombstone)
    (exists when)
    (one when)
    (eq 'Time' (type when))
    (or (absent _time) (and (one _time) (eq 'Time' (type _time))))
    (exists ev)
    (or (exists ac) (exists pv)))
  "
).each.to_a
indices = { 'ac' => 'n_cpi', 'pv' => 'n_spi' }
facts.each do |f|
  obsolete = []
  indices.each do |amount, index|
    denominator = f[amount]&.first
    next if denominator.nil?
    if denominator.is_a?(Numeric) && denominator.zero?
      obsolete << index if f['_id'] && f[index]
    elsif f[index].nil?
      f.public_send("#{index}=", (f.ev.to_r / denominator).to_f)
    end
  end
  Fbe.delete(f, *obsolete) unless obsolete.empty?
end
