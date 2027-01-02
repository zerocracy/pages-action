# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'factbase/term'
require 'fbe/award'
require 'fbe/fb'
require 'redcarpet'

props = {}
Fbe.fb.query('(and (eq what "pmp") (eq area "hr"))').each do |f|
  f.all_properties.each do |prop|
    props[prop] = f[prop].first unless props.key?(prop)
  end
end
htmls = []
props.each do |prop, q|
  next unless q.is_a?(String)
  next unless q.gsub(/#[^\n]*/, '').match?(/\A\s*\(\s*award\b/)
  md =
    begin
      Fbe::Award.new(q).bylaw.markdown
    rescue Fbe::Error => e
      $loog.warn("The bylaw '#{prop}' can't be rendered: #{e.message}")
      next
    end
  renderer = Redcarpet::Render::HTML.new(escape_html: true, xhtml: true)
  htmls << Redcarpet::Markdown.new(renderer, no_intra_emphasis: true).render(md)
end
return if htmls.empty?
rendered = htmls.join
bylaws = Fbe.fb.query('(eq what "bylaws")')
existing = bylaws.each.take(2)
return if existing.one? && existing.first['html'] == [rendered]
$fb.txn do |transaction|
  fb = Fbe.fb(fb: transaction, global: {})
  prior = transaction.query('(eq what "bylaws")')
  counts = prior.each.filter_map { |f| f['_id']&.first }.tally
  shared =
    counts.any? do |uid, count|
      fb.query(Factbase::Term.new(:eq, [:_id, uid])).each.take(count + 1).size > count
    end
  if shared
    $loog.warn('Skipping refresh because a bylaws ID is shared with other facts')
    next
  end
  prior.each.with_index { |f, i| f.retiring = i } if existing.size > 1
  prior.delete!
  s = fb.insert
  s.what = 'bylaws'
  s.html = rendered
end
