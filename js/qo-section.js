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
  const listeners = new globalThis.AbortController();
  const visible = controls.querySelector('input');
  for (const dataset of data.datasets) {
    const option = document.createElement('option');
    option.textContent = dataset.label;
    selector.add(option);
  }
  const table = controls.querySelector('table');
  const points = () => {
    if (!table) { return; }
    const dataset = data.datasets[selector.selectedIndex];
    table.caption.textContent = `Values for ${dataset.label}`;
    const body = table.tBodies[0];
    body.replaceChildren();
    dataset.data.forEach((value, index) => {
      const row = body.insertRow();
      const date = document.createElement('th');
      date.scope = 'row';
      date.textContent = 'Week containing ' + (data.fullDates?.[index] ?? data.labels[index]);
      row.appendChild(date);
      row.insertCell().textContent = value ?? 'No observation';
    });
  };
  const sync = (chart) => { visible.checked = chart.isDatasetVisible(selector.selectedIndex); };
  return {
    id: 'lineControls',
    afterInit(chart) {
      const first = data.datasets.findIndex((_dataset, index) => chart.isDatasetVisible(index));
      if (first >= 0) { selector.selectedIndex = first; }
      points();
      selector.addEventListener('change', () => {
        sync(chart);
        points();
      }, { signal: listeners.signal });
      visible.addEventListener('change', () => {
        chart.setDatasetVisibility(selector.selectedIndex, visible.checked);
        chart.update();
      }, { signal: listeners.signal });
      controls.hidden = false;
    },
    afterUpdate: sync,
    afterDestroy() {
      listeners.abort();
      selector.replaceChildren();
      controls.hidden = true;
    }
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
  const motion = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)');
  const plugins = controls && data.datasets.length ? [qo_line_controls(controls, data)] : [];
  if (motion) {
    let onChange;
    plugins.push({
      id: 'motionPreference',
      afterInit(chart) {
        onChange = ({ matches }) => {
          chart.stop();
          chart.options.animation = matches ? false : Chart.defaults.animation;
          chart.update('none');
        };
        motion.addEventListener('change', onChange);
      },
      afterDestroy() {
        motion.removeEventListener('change', onChange);
      }
    });
  }
  new Chart(ctx, {
    type: 'line',
    plugins,
    data: data,
    options: {
      animation: motion?.matches ? false : undefined,
      responsive: true,
      maintainAspectRatio: false,
      plugins: {
        legend: {
          position: 'right'
        },
        tooltip: {
          callbacks: {
            label: function(item) {
              const value = item.parsed.y;
              const notation = String(value).includes('e') ? 'scientific' : 'standard';
              const text = value?.toLocaleString(item.chart.options.locale, {
                maximumSignificantDigits: 17, notation
              }) ?? 'No observation';
              return item.dataset.label ? `${item.dataset.label}: ${text}` : text;
            },
            title: function(items) {
              const dates = items.map(item =>
                item.dataset?.observationDates?.[item.dataIndex] ?? data.fullDates?.[item.dataIndex] ?? item.label);
              if (dates.every(date => date === dates[0])) {
                return dates[0];
              }
              return items.map((item, index) => item.dataset.label + ': ' + dates[index]);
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
}
