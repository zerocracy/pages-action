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

def metric?(name)
  name == 'composite' || (!name.start_with?('n_') && name.match?(/^[a-z]+_[a-z]+.*$/))
end

def fits?(fact, name)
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
  facts.sort_by! { |f| f['when'].min }
  start = {}
  facts.each do |f|
    fresh = {}
    f.all_properties.each do |prop|
      next unless metric?(prop)
      unless fits?(f, prop)
        key = "n_#{prop}"
        fresh[key] = [] unless f[key].nil?
        next
      end
      current = value(f, prop)
      baseline = start[prop] ||= current
      next if baseline.zero?
      ratio = ((current - baseline) / baseline).to_f
      next unless ratio.finite?
      fresh["n_#{prop}"] = ratio
    end
    obsolete =
      f.all_properties.select do |prop|
        prop.start_with?('n_some_') && !fresh.key?(prop) && !f["average_#{prop.delete_prefix('n_some_')}"].nil?
      end
    rewrite = fresh.any? { |key, ratio| !f[key].nil? && f[key] != Array(ratio) }
    if rewrite || !obsolete.empty?
      f._id = (Fbe.fb.query('(max _id)').one || 0) + 1 if f['_id'].nil?
      id = f._id
      unless id.is_a?(Integer) && Fbe.fb.query("(eq _id #{id})").each.take(2).one?
        $loog.warn("Skipping normalization because the fact ID #{id.inspect} is invalid or shared")
        next
      end
    end
    unless obsolete.empty?
      Fbe.delete(f, *obsolete)
      f = Fbe.fb.query("(eq _id #{f._id})").each.first
    end
    next if fresh.empty?
    Fbe.overwrite(f, fresh)
  end
end
