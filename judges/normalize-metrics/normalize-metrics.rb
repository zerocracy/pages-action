# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fbe/fb'
require 'fbe/overwrite'
require 'time'

def instant(stamp)
  return stamp if stamp.is_a?(Time)
  raise(ArgumentError, 'Metric date must be a time or an ISO timestamp') unless stamp.is_a?(String)
  stamp = "#{stamp}T00:00:00" if stamp.match?(/\A\d{4}-\d{2}-\d{2}\z/)
  Time.iso8601(stamp.match?(/(?:Z|[+-]\d{2}(?::?\d{2})?)\z/i) ? stamp : "#{stamp}Z").utc
end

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
  facts = Fbe.fb.query("(and (eq what '#{qo}') (exists when))").each.to_a
  facts.sort_by! do |f|
    id = f['_id']&.first.to_s
    [f['when'].map { |stamp| instant(stamp) }.min, Integer(id, 10, exception: false) || Float::INFINITY, id]
  end
  start = {}
  facts.each do |f|
    fresh = {}
    f.all_properties.each do |prop|
      next unless fits?(f, prop)
      current = value(f, prop)
      baseline = start[prop] ||= current
      next if baseline.zero?
      ratio = ((current - baseline) / baseline).to_f
      next unless ratio.finite?
      fresh["n_#{prop}"] = ratio
    end
    next unless f['when'].one? && f.when.is_a?(Time)
    obsolete =
      f.all_properties.select do |prop|
        prop.start_with?('n_some_') && !fresh.key?(prop) && !f["average_#{prop.delete_prefix('n_some_')}"].nil?
      end
    obsolete.each { |prop| fresh[prop] = [] }
    next if fresh.empty?
    Fbe.overwrite(f, fresh)
  end
end
