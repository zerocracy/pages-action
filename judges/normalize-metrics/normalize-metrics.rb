# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/delete'
require 'fbe/fb'
require 'fbe/overwrite'

def finite?(value)
  value.is_a?(Numeric) && (!value.is_a?(Float) || value.finite?)
end

def usable?(values)
  !values.nil? && !values.empty? && values.all? { |v| finite?(v) }
end

def fits?(fact, name)
  return false unless name == 'composite' || name.match?(/^[a-z]+_[a-z]+.*$/)
  return false if name.start_with?('n_')
  return false if name.start_with?('some_') && usable?(fact["average_#{name.delete_prefix('some_')}"])
  usable?(fact[name])
end

def value(fact, name)
  vv = fact[name]
  return vv.sum(&:to_r) / vv.size if name.start_with?('some_')
  return vv.first.to_r unless name.start_with?('total_') && fact['since']
  days = (fact['when'].min.to_r - fact['since'].min.to_r) / 86_400
  return vv.first.to_r unless days.positive?
  vv.first.to_r / days
end

%w[quantity-of-deliverables quality-of-service].each do |qo|
  facts = Fbe.fb.query("(and (eq what '#{qo}') (exists when))").each.to_a
  facts.sort_by! { |f| f['when'].min }
  next if facts.empty?
  start = {}
  first = facts.first
  first.all_properties.each do |prop|
    next unless fits?(first, prop)
    start[prop] = value(first, prop)
  end
  facts.drop(1).each do |f|
    f.all_properties.each do |prop|
      next unless fits?(f, prop)
      start[prop] = value(f, prop) if start[prop].nil?
    end
  end
  facts.each do |f|
    obsolete =
      f.all_properties.select do |prop|
        prop.start_with?('n_some_') && !f["average_#{prop.delete_prefix('n_some_')}"].nil?
      end
    unless obsolete.empty?
      Fbe.delete(f, *obsolete)
      f = Fbe.fb.query("(eq _id #{f._id})").each.first
    end
    fresh = {}
    f.all_properties.each do |prop|
      next unless fits?(f, prop)
      next if start[prop].zero?
      s = start[prop]
      ratio = ((value(f, prop) - s) / s).to_f
      next unless ratio.finite?
      fresh["n_#{prop}"] = ratio
    end
    next if fresh.empty?
    Fbe.overwrite(f, fresh)
  end
end
