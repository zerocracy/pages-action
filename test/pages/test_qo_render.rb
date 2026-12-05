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

  def test_dates_the_point_by_its_own_observation_when_a_week_combines_metrics
    data = { labels: %w[7/3 7/10], fullDates: ['3 JUL 2024', '10 JUL 2024'] }
    item = { dataset: { observationDates: ['1 JUL 2024', nil] }, dataIndex: 0, label: '7/3' }
    assert_equal('1 JUL 2024', title(data, item))
    assert_equal('10 JUL 2024', title(data, item.merge(dataIndex: 1)))
  end

  def test_identifies_the_dates_of_coincident_points_from_different_observations
    data = { labels: ['7/3'], fullDates: ['3 JUL 2024'] }
    earlier = { dataset: { label: 'Composite', observationDates: ['1 JUL 2024'] }, dataIndex: 0 }
    later = { dataset: { label: 'Pulls' }, dataIndex: 0 }
    assert_equal(['Composite: 1 JUL 2024', 'Pulls: 3 JUL 2024'], title(data, earlier, later))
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

  private

  def title(data, *items)
    rendered(data, "configuration.options.plugins.tooltip.callbacks.title(#{items.to_json})")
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
