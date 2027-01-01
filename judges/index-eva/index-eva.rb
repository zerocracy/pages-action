# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/delete'
require 'fbe/fb'

facts = Fbe.fb.query(
  "
  (and
    (eq what 'earned-value')
    (exists when)
    (one when)
    (or (absent _id) (and (one _id) (eq 'Integer' (type _id))))
    (eq 'Time' (type when))
    (or (absent _time) (and (one _time) (eq 'Time' (type _time))))
    (exists ev)
    (or (exists ac) (exists pv)))
  "
).each.to_a
indices = { 'ac' => 'n_cpi', 'pv' => 'n_spi' }
counts = nil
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
  next if obsolete.empty?
  if counts.nil?
    counts = Fbe.fb.query('(exists _id)').each.lazy.map do |row|
      ids = row['_id']
      ids.first if ids.size == 1 && ids.first.is_a?(Integer)
    end.tally
    $loog.warn('Skipping index removal because of malformed fact IDs') if counts.key?(nil)
  end
  next if counts.key?(nil)
  unless counts[f['_id'].first] == 1
    $loog.warn('Skipping index removal because the earned-value ID is shared')
    next
  end
  Fbe.delete(f, *obsolete)
end
