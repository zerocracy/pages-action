/**
 * SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
 * SPDX-License-Identifier: MIT
 */

/* exported qo_render */

/**
 * Keep the chart line selector in step with the canvas legend.
 * @param controls The disclosure containing the line selector
 * @param data The chart data in legend order
 */
function qo_line_controls(controls, data) {
  const selector = controls.querySelector('select');
  const visible = controls.querySelector('input');
  for (const dataset of data.datasets) {
    const option = document.createElement('option');
    option.textContent = dataset.label;
    selector.add(option);
  }
  const sync = (chart) => { visible.checked = chart.isDatasetVisible(selector.selectedIndex); };
  return {
    id: 'lineControls',
    afterInit(chart) {
      selector.addEventListener('change', () => sync(chart));
      visible.addEventListener('change', () => {
        chart.setDatasetVisibility(selector.selectedIndex, visible.checked);
        chart.update();
      });
      controls.hidden = false;
    },
    afterUpdate: sync
  };
}

/**
 * Render QO canvas.
 * @param canvas The ID of "canvas" element in HTML
 * @param data Hash with data for the Chart
 */
function qo_render(canvas, data) {
  const ctx = document.getElementById(canvas);
  ctx.parentNode.style.height = '10em';
  const controls = document.getElementById(`${canvas}-lines`);
  new Chart(ctx, {
    type: 'line',
    plugins: controls && data.datasets.length ? [qo_line_controls(controls, data)] : [],
    data: data,
    options: {
      responsive: true,
      maintainAspectRatio: false,
      plugins: {
        legend: {
          position: 'right'
        },
        tooltip: {
          callbacks: {
            title: function(items) {
              if (data.fullDates) {
                return data.fullDates[items[0].dataIndex];
              }
              return items[0].label;
            }
          }
        }
      },
      scales: {
        x: {
          ticks: {
            maxRotation: 45,
            autoSkip: true,
            maxTicksLimit: 12
          }
        }
      }
    }
  });
  const fallback = document.getElementById(`${canvas}-data`);
  if (fallback && Chart.getChart(ctx)?.ctx) {
    fallback.hidden = true;
  }
}
