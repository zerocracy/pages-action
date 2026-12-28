# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'

common =
  "
  (eq what 'earned-value')
  (exists when)
  (one when)
  (eq 'Time' (type when))
  (or (absent _time) (and (one _time) (eq 'Time' (type _time))))
  (exists ev)
  "

Fbe.fb.query(
  "
  (and
    #{common}
    (exists ac)
    (absent n_cpi))
  "
).each do |f|
  f.n_cpi = (f.ev.to_r / f.ac).to_f unless f.ac.zero?
end

Fbe.fb.query(
  "
  (and
    #{common}
    (exists pv)
    (absent n_spi))
  "
).each do |f|
  f.n_spi = (f.ev.to_r / f.pv).to_f unless f.pv.zero?
end
