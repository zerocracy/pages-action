# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'open3'
require_relative '../test__helper'

class TestQoRender < Minitest::Test
  def test_uses_the_full_date_for_the_hovered_point
    data = { labels: ['1/2', '2/3'], fullDates: ['2 JAN 2026', '3 FEB 2026'] }
    assert_equal('3 FEB 2026', title(data, { dataIndex: 1, label: '2/3' }))
  end

  def test_falls_back_to_the_axis_label_without_full_dates
    assert_equal('2/3', title({ labels: ['2/3'] }, { dataIndex: 0, label: '2/3' }))
  end

  def test_lets_the_chart_fill_a_parent_of_fixed_height
    assert_equal('10em', rendered({ labels: [] }, 'canvas.parentNode.style.height'))
    assert_nil(rendered({ labels: [] }, 'canvas.style.height || null'))
  end

  def test_redraws_the_chart_when_its_container_changes_size
    assert(rendered({ labels: [] }, 'configuration.options.responsive'))
    refute(rendered({ labels: [] }, 'configuration.options.maintainAspectRatio'))
  end

  def test_keeps_the_line_selector_and_legend_visibility_in_sync
    script = [
      'const canvas = { parentNode: { style: {} } };',
      'const options = [];',
      'const select = { selectedIndex: 0, add: (o) => options.push(o.textContent) };',
      'const checkbox = {};',
      'for (const el of [select, checkbox]) { el.addEventListener = (name, fn) => { el[name] = fn; }; }',
      'const controls = { hidden: true, querySelector: (q) => ({ select, input: checkbox })[q] };',
      'global.document = { getElementById: (id) => ({ qos: canvas, "qos-lines": controls })[id],',
      '  createElement: () => ({}) };',
      'let chart;',
      'global.Chart = class {',
      '  constructor(_canvas, config) {',
      '    chart = this; this.shown = config.data.datasets.map(d => !d.hidden);',
      '    this.plugins = config.plugins || []; this.plugins.forEach(p => p.afterInit(this)); this.update();',
      '  }',
      '  isDatasetVisible(i) { return this.shown[i]; }',
      '  setDatasetVisibility(i, visible) { this.shown[i] = visible; }',
      '  update() { this.plugins.forEach(p => p.afterUpdate(this)); }',
      '};',
      File.read(File.join(__dir__, '../../js/qo-section.js')),
      'qo_render("qos", { datasets: [{ label: "Composite" }, { label: "Build MTTR", hidden: true }] });',
      'const result = [options, controls.hidden, checkbox.checked];',
      'select.selectedIndex = 1; select.change?.(); result.push(checkbox.checked);',
      'checkbox.checked = true; checkbox.change?.(); result.push(chart.shown.slice());',
      'chart.setDatasetVisibility(1, false); chart.update(); result.push(checkbox.checked);',
      'process.stdout.write(JSON.stringify(result));'
    ].join("\n")
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal([['Composite', 'Build MTTR'], false, true, false, [true, true], false], JSON.parse(out))
  end

  def test_hides_the_static_data_only_after_chart_initialization_succeeds
    script = [
      'const fallback = {hidden:false};',
      'const canvas = {parentNode:{style:{}}};',
      'global.document = {getElementById:(id) => ({chart:canvas, "chart-data":fallback})[id]};',
      File.read(File.join(__dir__, '../../js/qo-section.js')),
      'global.Chart = class {constructor() {throw new Error("unavailable");}};',
      'try {qo_render("chart", {datasets:[]});} catch (_) {}',
      'const states = [fallback.hidden];',
      'global.Chart = class {',
      '  constructor(node) {this.ctx = node.getContext("2d"); Chart.active = this;}',
      '  static getChart() {return Chart.active;}',
      '};',
      'canvas.getContext = () => null;',
      'qo_render("chart", {datasets:[]}); states.push(fallback.hidden);',
      'canvas.getContext = () => ({});',
      'qo_render("chart", {datasets:[]}); states.push(fallback.hidden);',
      'process.stdout.write(JSON.stringify(states));'
    ].join("\n")
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal([false, false, true], JSON.parse(out))
  end

  private

  def title(data, item)
    rendered(data, "configuration.options.plugins.tooltip.callbacks.title([#{item.to_json}])")
  end

  def rendered(data, expression)
    script = [
      'const canvas = { style: {}, parentNode: { style: {} } };',
      "global.document = { getElementById: (id) => id === 'chart' ? canvas : null };",
      'let configuration;',
      'global.Chart = class { constructor(_context, config) { configuration = config; } };',
      File.read(File.join(__dir__, '../../js/qo-section.js')),
      "qo_render('chart', #{{ datasets: [] }.merge(data).to_json});",
      "process.stdout.write(JSON.stringify(#{expression}));"
    ].join("\n")
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    JSON.parse(out)
  end
end
