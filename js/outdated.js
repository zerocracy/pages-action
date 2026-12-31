/**
 * SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
 * SPDX-License-Identifier: MIT
 */

/**
 * Time constants in milliseconds
 */
const TIME_UNITS = {
  SECOND: 1000,
  MINUTE: 60 * 1000,
  HOUR: 60 * 60 * 1000,
  DAY: 24 * 60 * 60 * 1000
};
const OUTDATED_THRESHOLD_HOURS = 24;

/**
 * Calculates the difference in months between two dates
 * @param {Date} startDate - The earlier date
 * @param {Date} endDate - The later date
 * @returns {number} Number of months difference
 */
function getMonthsDifference(startDate, endDate) {
  const shifted = (months) => {
    const moved = new Date(startDate.getTime());
    moved.setUTCDate(1);
    moved.setUTCMonth(moved.getUTCMonth() + months);
    const lastDay = new Date(Date.UTC(moved.getUTCFullYear(), moved.getUTCMonth() + 1, 0)).getUTCDate();
    moved.setUTCDate(Math.min(startDate.getUTCDate(), lastDay));
    return moved;
  };
  let totalMonths = (endDate.getUTCFullYear() - startDate.getUTCFullYear()) * 12 + endDate.getUTCMonth() - startDate.getUTCMonth();
  while (totalMonths > 0 && shifted(totalMonths) > endDate) {
    totalMonths -= 1;
  }
  return Math.max(0, totalMonths);
}

/**
 * Formats a time difference as a human-readable relative time string
 * @param {number} diffInMs - Time difference in milliseconds
 * @param {Date} startDate - The start date for accurate month/year calculation
 * @returns {string} Formatted relative time string
 */
function formatRelativeTime(diffInMs, startDate) {
  const future = diffInMs < 0;
  const endDate = new Date(startDate.getTime() + diffInMs);
  const span = Math.abs(diffInMs);
  const totalMonths = future ? getMonthsDifference(endDate, startDate) : getMonthsDifference(startDate, endDate);
  const years = Math.floor(totalMonths / 12);
  const months = totalMonths % 12;
  const days = Math.floor(span / TIME_UNITS.DAY);
  const hours = Math.floor(span / TIME_UNITS.HOUR);
  const minutes = Math.floor(span / TIME_UNITS.MINUTE);
  const label = (count, unit) => {
    const amount = count === 1 ? `one ${unit}` : `${count} ${unit}s`;
    return future ? `in ${amount}` : `${amount} ago`;
  };
  const timeUnits = [
    { value: years, unit: 'year' },
    { value: months, unit: 'month' },
    { value: days, unit: 'day' },
    { value: hours, unit: 'hour' },
    { value: minutes, unit: 'minute' }
  ];
  const matchedUnit = timeUnits.find((unit) => unit.value > 0);
  return matchedUnit ? label(matchedUnit.value, matchedUnit.unit) : 'just now';
}

/**
 * Match the report's UTC default for timestamps without a zone.
 * @param {string} value - The datetime attribute of a report timestamp
 * @returns {number} Milliseconds since the Unix epoch
 */
function parseReportTime(value) {
  const unzoned = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?$/;
  return Date.parse(unzoned.test(value) ? value + 'Z' : value);
}

/**
 * Displays a warning message if the page is outdated
 */
function displayOutdatedWarning() {
  const time = parseReportTime($("#generated-time").attr("datetime"));
  if (isNaN(time)) {
    console.error("Could not parse the generated time");
    return;
  }
  const cutoff = parseReportTime($("#report-cutoff").attr("datetime"));
  const now = Date.now();
  const threshold = OUTDATED_THRESHOLD_HOURS * TIME_UNITS.HOUR;
  let description;
  if (now - time > threshold) {
    description = `This page was generated ${formatRelativeTime(now - time, new Date(time))}.`;
  } else if (now - cutoff > threshold) {
    description = `The report cutoff was ${formatRelativeTime(now - cutoff, new Date(cutoff))}.`;
  }
  const warning = $("#page-outdated-warning");
  if (description) {
    const message = `${description} The information is most probably outdated.`;
    if (warning.length === 0) {
      $('footer').prepend(`<p id="page-outdated-warning" class='red'>${message}</p>`);
    } else if (warning.text() !== message) {
      warning.text(message);
    }
  } else if (warning.length > 0) {
    warning.remove();
  }
}

/**
 * Updates the time element with relative time display
 */
function updateTimeDisplay() {
  $("time.relative-time[datetime]").each(function (index, element) {
    const $element = $(element);
    const stamp = $element.attr('datetime');
    if (/^\d{4}-\d{2}-\d{2}$/.test(stamp)) { return; }
    const publishedDate = parseReportTime(stamp);
    if (isNaN(publishedDate)) {
      console.error("Could not parse date and time");
      return;
    }
    const currentDate = new Date();
    const timeDiff = currentDate - publishedDate;
    const startDate = new Date(publishedDate);
    const relativeTime = formatRelativeTime(timeDiff, startDate);
    if ($element.text() !== relativeTime) {
      $element.text(relativeTime);
    }
  });
}

$(function() {
  updateTimeDisplay();
  displayOutdatedWarning();
  setInterval(function() {
    updateTimeDisplay();
    displayOutdatedWarning();
  }, TIME_UNITS.MINUTE);
});
