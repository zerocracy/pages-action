# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'cgi/escape'
require 'fbe/award'
require 'fbe/fb'
require 'redcarpet'

props = {}
Fbe.fb.query('(and (eq what "pmp") (eq area "hr"))').each do |f|
  f.all_properties.each do |prop|
    props[prop] = f[prop].first unless props.key?(prop)
  end
end
renderer =
  Class.new(Redcarpet::Render::HTML) do
    def link(link, title, content)
      return if link.to_s.empty? || !allowed?(link)
      tip = " title=\"#{CGI.escapeHTML(title)}\"" unless title.to_s.empty?
      "<a href=\"#{CGI.escapeHTML(link)}\"#{tip}>#{content}</a>"
    end

    def autolink(link, type)
      return unless type == :url && allowed?(link)
      safe = CGI.escapeHTML(link)
      "<a href=\"#{safe}\">#{safe}</a>"
    end

    def allowed?(url)
      scheme = url.to_s.gsub(/[\x00-\x20]/, '')[%r{\A([^/?#:]*):}, 1]
      scheme.nil? || %w[http https].include?(scheme.downcase)
    end
  end
htmls = []
props.each do |prop, q|
  next unless q.is_a?(String)
  next unless q.match?(/\A\s*\(\s*award\b/)
  md =
    begin
      Fbe::Award.new(q).bylaw.markdown
    rescue Fbe::Error => e
      $loog.warn("The bylaw '#{prop}' can't be rendered: #{e.message}")
      next
    end
  htmls << Redcarpet::Markdown.new(renderer.new(escape_html: true), no_intra_emphasis: true).render(md)
end
return if htmls.empty?
rendered = htmls.join
bylaws = Fbe.fb.query('(eq what "bylaws")')
existing = bylaws.each.take(2)
return if existing.one? && existing.first['html'] == [rendered]
$fb.txn do |transaction|
  fb = Fbe.fb(fb: transaction, global: {})
  fb.query('(eq what "bylaws")').delete!
  s = fb.insert
  s.what = 'bylaws'
  s.html = rendered
end
