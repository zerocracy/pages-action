# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'open3'
require_relative '../test__helper'

class TestQoRender < Minitest::Test
  def test_disables_chart_animation_when_the_reader_prefers_reduced_motion
    refute(rendered({}, 'configuration.options.animation ?? "default"', reduced_motion: true))
    assert_equal('default', rendered({}, 'configuration.options.animation ?? "default"', reduced_motion: false))
  end

  def test_exposes_the_selected_chart_series_by_plotted_week
    source = File.read(File.join(__dir__, '../../js/qo-section.js'))
    script = <<~JS
      const rows = [];
      const select = { selectedIndex: 0, add() {}, addEventListener(_name, callback) { this.change = callback; } };
      const input = { addEventListener() {} };
      const body = {
        replaceChildren() { rows.length = 0; },
        insertRow() {
          const cells = [];
          rows.push(cells);
          return { appendChild(cell) { cells.push(cell); }, insertCell() { const v = {}; cells.push(v); return v; } };
        }
      };
      const table = { caption: {}, tBodies: [body] };
      const controls = { querySelector: (query) => ({ select, input, table })[query] };
      global.document = { createElement: () => ({}) };
      #{source}
      const data = { labels: ['7/5', '7/8'], fullDates: ['5 JUL 2024', '8 JUL 2024'], datasets: [
        { label: 'Issue lifetime', data: [2, 3], hidden: true },
        { label: 'Composite', data: [0, null], observationDates: ['1 JUL 2024', null] }
      ] };
      qo_line_controls(controls, data).afterInit({ isDatasetVisible: index => !data.datasets[index].hidden });
      const read = () => [table.caption.textContent, rows.map(row => row.map(cell => cell.textContent))];
      const states = [read()];
      select.selectedIndex = 0;
      select.change();
      states.push(read());
      process.stdout.write(JSON.stringify(states));
    JS
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    values = JSON.parse(out)
    first = 'Week containing 5 JUL 2024'
    second = 'Week containing 8 JUL 2024'
    assert_equal(['Values for Composite', [[first, 0], [second, 'No observation']]], values.first)
    assert_equal(['Values for Issue lifetime', [[first, 2], [second, 3]]], values.last)
  end

  def test_uses_the_full_date_for_the_hovered_point
    data = { labels: ['1/2', '2/3'], fullDates: ['2 JAN 2026', '3 FEB 2026'] }
    assert_equal('3 FEB 2026', title(data, { dataIndex: 1, label: '2/3' }))
  end

  def test_tooltips_distinguish_small_changes_in_the_observed_value
    values = [0, 0.0002, -0.0002, 0.5001, 10_001.25, 1.0e-80, nil]
    labels = rendered({}, <<~JS)
      #{values.to_json}.map(value => configuration.options.plugins.tooltip.callbacks.label({
        chart: { options: { locale: 'en-US' } }, dataset: { label: 'Total Issues' }, parsed: { y: value }
      }))
    JS
    expected = %w[0 0.0002 -0.0002 0.5001 10,001.25 1E-80] + ['No observation']
    assert_equal(expected.map { |value| "Total Issues: #{value}" }, labels)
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

  def test_reuses_line_controls_without_updating_the_destroyed_chart
    source = File.read(File.join(__dir__, '../../js/qo-section.js'))
    script = <<~JS
      const labels = [], changed = [];
      const select = Object.assign(new EventTarget(), {
        selectedIndex: 0,
        add(option) { labels.push(option.textContent); },
        replaceChildren() { labels.length = 0; }
      });
      const input = new EventTarget();
      const controls = { querySelector: query => ({ select, input })[query] };
      global.document = { createElement: () => ({}) };
      #{source}
      function mount(label) {
        const plugin = qo_line_controls(controls, { datasets: [{ label }] });
        plugin.afterInit({
          isDatasetVisible: () => true,
          setDatasetVisibility: () => changed.push(label),
          update() {}
        });
        return plugin;
      }
      mount('Issues').afterDestroy?.();
      const hidden = controls.hidden;
      mount('Commits');
      input.dispatchEvent(new Event('change'));
      process.stdout.write(JSON.stringify([hidden, controls.hidden, labels, changed]));
    JS
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal([true, false, ['Commits'], ['Commits']], JSON.parse(out))
  end

  def test_routes_line_controls_to_their_own_chart_on_vitals
    source = File.read(File.join(__dir__, '../../js/qo-section.js'))
    script = <<~JS
      #{source}
      const ids = ['quality-of-service', 'quantity-of-deliverables', 'earned-value'];
      const elements = new Map();
      const changes = [];
      global.document = { createElement: () => ({}), getElementById: id => elements.get(id) };
      global.Chart = class {
        constructor(canvas, config) {
          this.id = canvas.id;
          config.plugins.forEach(plugin => plugin.afterInit(this));
        }
        isDatasetVisible() { return true; }
        setDatasetVisibility(index, visible) { changes.push([this.id, index, visible]); }
        update() {}
      };
      const inputs = ids.map(id => {
        const input = new EventTarget();
        const select = Object.assign(new EventTarget(), { selectedIndex: 0, add() {} });
        elements.set(id, { id, parentNode: { style: {} } });
        elements.set(id + '-lines', { querySelector: name => ({ input, select })[name] });
        return input;
      });
      ids.forEach(id => qo_render(id, { datasets: [{ label: id }] }));
      for (const index of [2, 0, 1]) {
        inputs[index].checked = false;
        inputs[index].dispatchEvent(new Event('change'));
      }
      process.stdout.write(JSON.stringify(changes));
    JS
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    names = %w[earned-value quality-of-service quantity-of-deliverables]
    assert_equal(names.map { |id| [id, 0, false] }, JSON.parse(out))
  end

  def test_updates_motion_preferences_until_the_chart_is_destroyed
    source = File.read(File.join(__dir__, '../../js/qo-section.js'))
    script = <<~JS
      const canvas = { parentNode: { style: {} } };
      const select = { selectedIndex: 0, add() {}, addEventListener() {}, replaceChildren() {} };
      const checkbox = { addEventListener(_event, fn) { this.change = fn; } };
      const controls = { querySelector: query => ({ select, input: checkbox })[query] };
      const listeners = new Set();
      const motion = { matches: false,
        addEventListener(event, fn) { if (event === 'change') listeners.add(fn); },
        removeEventListener(event, fn) { if (event === 'change') listeners.delete(fn); },
        change(matches) { this.matches = matches; for (const fn of listeners) fn({ matches }); }
      };
      global.matchMedia = () => motion;
      global.document = { createElement: () => ({}), getElementById: id => id === 'qos' ? canvas : controls };
      let chart;
      const events = [];
      global.Chart = class {
        static defaults = { animation: 'default' };
        constructor(_ctx, config) {
          chart = this;
          this.options = config.options;
          this.plugins = config.plugins;
          this.plugins.forEach(plugin => plugin.afterInit?.(this));
        }
        stop() { events.push('stop'); }
        update(mode) { events.push([mode ?? 'default', this.options.animation]); }
        isDatasetVisible() { return true; }
        setDatasetVisibility(index, visible) { events.push([index, visible]); }
        destroy() { this.plugins.forEach(plugin => plugin.afterDestroy?.(this)); }
      };
      #{source}
      qo_render('qos', { datasets: [{ label: 'Composite' }] });
      events.push(listeners.size);
      motion.change(true);
      checkbox.checked = false;
      checkbox.change();
      motion.change(false);
      chart.destroy();
      events.push(listeners.size);
      motion.change(true);
      process.stdout.write(JSON.stringify(events));
    JS
    out, status = Open3.capture2('node', '-e', script)
    assert_predicate(status, :success?, out)
    assert_equal(
      [1, 'stop', ['none', false], [0, false], ['default', false], 'stop', %w[none default], 0],
      JSON.parse(out)
    )
  end

  private

  def title(data, item)
    rendered(data, "configuration.options.plugins.tooltip.callbacks.title([#{item.to_json}])")
  end

  def rendered(data, expression, reduced_motion: false)
    script = [
      'const canvas = { style: {}, parentNode: { style: {} } };',
      "global.document = { getElementById: (id) => id === 'chart' ? canvas : null };",
      "const reduced = #{reduced_motion};",
      "global.matchMedia = (query) => ({ matches: reduced && query === '(prefers-reduced-motion: reduce)' });",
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
