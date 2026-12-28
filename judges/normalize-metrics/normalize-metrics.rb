# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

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
  return finite?(fact[name]&.first) unless name.start_with?('some_')
  !finite?(fact["average_#{name.delete_prefix('some_')}"]&.first) && usable?(fact[name])
end

def value(fact, name)
  vv = fact[name]
  return vv.first.to_r unless name.start_with?('some_')
  vv.sum(&:to_r) / vv.size
end

%w[quantity-of-deliverables quality-of-service].each do |qo|
  facts = Fbe.fb.query("(and (eq what '#{qo}') (exists when) (absent stale) (absent tombstone))").each.to_a
  positions = facts.each_with_index.to_h
  facts.sort_by! do |f|
    id = f['_id']&.first.to_s
    [f['when'].min, Integer(id, 10, exception: false) || Float::INFINITY, id, positions.fetch(f)]
  end
  start = {}
  tied = []
  facts.each do |f|
    fresh = {}
    f.all_properties.each do |prop|
      next unless fits?(f, prop)
      current = value(f, prop)
      baseline = start[prop] ||= current
      key = "n_#{prop}"
      ratio = baseline.zero? ? nil : ((current - baseline) / baseline).to_f
      if ratio&.finite?
        fresh[key] = ratio
      elsif !f[key].nil?
        fresh[key] = []
      end
    end
    obsolete =
      f.all_properties.select do |prop|
        prop.start_with?('n_some_') && !fresh.key?(prop) && !f["average_#{prop.delete_prefix('n_some_')}"].nil?
      end
    obsolete.each { |prop| fresh[prop] = [] }
    if f['_id'].nil?
      tied.clear if !tied.empty? && tied.first['when'].min != f['when'].min
      tied << f
      if fresh.any? { |key, ratio| !f[key].nil? && f[key] != Array(ratio) }
        highest = Fbe.fb.query('(max _id)').one || 0
        tied.each_with_index { |row, i| row._id = highest + i + 1 }
        tied.clear
      end
    end
    next if fresh.empty?
    Fbe.overwrite(f, fresh)
  end
end
