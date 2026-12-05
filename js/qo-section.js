/**
 * SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
 * SPDX-License-Identifier: MIT
 */

/* exported qo_render */

/**
 * Render QO canvas.
 * @param canvas The ID of "canvas" element in HTML
 * @param data Hash with data for the Chart
 */
function qo_render(canvas, data) {
  const ctx = document.getElementById(canvas);
  ctx.parentNode.style.height = '10em';
  new Chart(ctx, {
    type: 'line',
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
