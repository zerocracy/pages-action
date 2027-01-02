/**
 * SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
 * SPDX-License-Identifier: MIT
 */

$(() => {
  const copy = async ($button) => {
    try {
      const clipboard = navigator.clipboard;
      if (!clipboard || typeof clipboard.writeText !== 'function') {
        alert('The clipboard is inaccessible!');
        return;
      }
      if (!window.isSecureContext) {
        alert('Cannot copy to clipboard!');
        return;
      }
      await clipboard.writeText($button.attr('data-text'));
    } catch {
      alert('Failed to copy to clipboard!');
      return;
    }
    const $check = $('<span class="darkgreen"> ✓ Copied</span>');
    $button.siblings('[role="status"]').append($check);
    $check.delay(1000).fadeOut(() => $check.remove());
  };
  $('.copy').click((event) => {
    copy($(event.currentTarget));
    return false;
  });
});
