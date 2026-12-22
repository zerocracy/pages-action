# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'nokogiri'
require 'open3'
require 'qbash'
require 'shellwords'
require 'tmpdir'
require_relative '../test__helper'

class TestAwardsHeader < Minitest::Test
  def test_keeps_both_header_rows_together_at_the_viewport_top
    seen = measured(1440)
    middle = seen['middle']
    assert_operator(middle['table']['top'], :<, -middle['head']['height'], 'the table did not scroll under the header')
    assert_in_delta(0, middle['head']['top'], 1, 'the header scrolled away from the viewport top')
    assert_in_delta(middle['head']['top'], middle['first']['top'], 1, 'the first header row left the header')
    assert_in_delta(middle['first']['bottom'], middle['second']['top'], 1, 'the header rows came apart')
    assert_in_delta(middle['head']['bottom'], middle['second']['bottom'], 1, 'the second header row left the header')
  end

  def test_lets_the_header_leave_with_the_end_of_the_table
    finish = measured(1440)['end']
    assert_operator(finish['head']['bottom'], :<=, finish['table']['bottom'] + 1, 'the header outlived the table')
    assert_operator(finish['head']['bottom'], :<=, 1, 'the header stayed on screen after the table ended')
  end

  def test_keeps_the_header_hidden_on_a_narrow_screen
    seen = measured(640)
    assert_operator(seen['width'], :<=, 1024, 'the viewport is not narrow')
    assert_equal('none', seen['display'], 'the narrow-screen layout shows the header')
    assert_equal(0, seen['middle']['head']['height'], 'the hidden header takes space')
  end

  private

  def measured(width)
    chrome = browser
    skip('Chrome is not installed') if chrome.nil?
    saxon = File.join(__dir__, '../../target/saxon.jar')
    skip("Saxon not built at #{saxon}") unless File.exist?(saxon)
    css = File.join(__dir__, '../../target/css/main.css')
    skip("CSS not built at #{css}") unless File.exist?(css)
    Dir.mktmpdir do |dir|
      html = File.join(dir, 'vitals.html')
      vitals(saxon, File.read(css), html)
      dom, err, status = Open3.capture3(
        chrome, '--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars',
        "--user-data-dir=#{File.join(dir, 'profile')}", "--window-size=#{width},900",
        '--virtual-time-budget=15000', '--dump-dom', "file:///#{html.delete_prefix('/')}"
      )
      assert_predicate(status, :success?, err)
      pre = Nokogiri::HTML(dom).at_css('pre#measured')
      refute_nil(pre, "#{dom}\n#{err}")
      seen = JSON.parse(pre.text)
      skip('Tacit CSS could not be loaded') unless seen['tacit']
      seen
    end
  end

  def browser
    given = ENV.fetch('CHROME', nil)
    return given if given && File.executable?(given)
    dirs = ENV.fetch('PATH', '').split(File::PATH_SEPARATOR)
    %w[google-chrome chromium chromium-browser].product(dirs).map { |n, d| File.join(d, n) }.find do |f|
      File.file?(f) && File.executable?(f)
    end
  end

  def vitals(saxon, css, html)
    input = File.join(File.dirname(html), 'input.xml')
    awards =
      (1..60).map do |i|
        "<f><when>2024-09-2#{i % 5}T10:00:00Z</when><award>#{i}</award><who>#{1000 + i}</who>" \
          "<who_name>user#{i}</who_name><is_human>1</is_human><why>test</why></f>"
      end
    File.write(input, "<?xml version='1.0' encoding='UTF-8'?><fb>#{awards.join}</fb>")
    tacit = 'https://cdn.jsdelivr.net/npm/tacit-css@1.9.7/dist/tacit-css.min.css|' \
            'D/LLHCkqHnoJ7y04sSEBX95s7wMjBn45wtHneRfp03QBgt6+a6Pz2eLUC4N1CAI0'
    qbash(
      [
        "java -cp #{Shellwords.escape(File.join(File.dirname(saxon), '*'))} net.sf.saxon.Transform",
        "-s:#{Shellwords.escape(input)}",
        "-xsl:#{Shellwords.escape(File.join(__dir__, '../../xsl/vitals.xsl'))}",
        "-o:#{Shellwords.escape(html)}"
      ] + [
        'today=2024-09-26T04:04:04Z', 'name=test', 'palette=classic', 'url=', 'version=0.0.1',
        'latest-version=0.0.1', 'fbe=0.0.50', 'adless=true', 'logo=', 'js-links=',
        "css-links=#{tacit}", "css=#{css}", "js=#{probe}"
      ].map { |p| Shellwords.escape(p) },
      stdout: fake_loog
    )
  end

  def probe
    <<~JS
      window.addEventListener('load', function () {
        var tacit = Array.prototype.some.call(document.styleSheets, function (s) {
          try { return !!s.href && s.href.indexOf('tacit-css') >= 0 && s.cssRules.length > 0; } catch (e) { return false; }
        });
        var spacer = document.createElement('div');
        spacer.style.height = '3000px';
        document.body.appendChild(spacer);
        var table = document.getElementById('awards');
        var head = table.tHead;
        var box = function (e) { return e.getBoundingClientRect().toJSON(); };
        var at = function (y) {
          window.scrollTo({ top: y, behavior: 'instant' });
          return { head: box(head), first: box(head.rows[0]), second: box(head.rows[1]), table: box(table) };
        };
        var start = table.getBoundingClientRect().top + window.scrollY;
        var seen = {
          tacit: tacit,
          width: window.innerWidth,
          display: getComputedStyle(head).display,
          middle: at(start + table.offsetHeight / 2),
          end: at(start + table.offsetHeight)
        };
        var pre = document.createElement('pre');
        pre.id = 'measured';
        pre.textContent = JSON.stringify(seen);
        document.body.appendChild(pre);
      });
    JS
  end
end
