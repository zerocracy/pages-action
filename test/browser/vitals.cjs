// SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
// SPDX-License-Identifier: MIT

const assert = require('node:assert/strict');
const { after, before, test } = require('node:test');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright-core');

let browser;
let page;

before(async () => {
  browser = await chromium.launch({ executablePath: process.env.CHROME_BIN });
  page = await browser.newPage();
  await page.route('**/*', route => {
    const type = route.request().resourceType();
    return ['document', 'stylesheet'].includes(type) ? route.continue() : route.abort();
  });
  await page.goto(pathToFileURL('pages/test-vitals.html').href);
  const styles = await page.locator('link[rel="stylesheet"]').evaluateAll(
    links => links.map(link => ({ url: link.href, loaded: Boolean(link.sheet) }))
  );
  assert.ok(styles.length >= 3, 'the generated report must include the normal Vitals stylesheets');
  for (const style of styles) assert.ok(style.loaded, `stylesheet did not load: ${style.url}`);
  await page.addScriptTag({ path: require.resolve('axe-core/axe.min.js') });
});

after(async () => { await browser?.close(); });

test('links within paragraphs remain recognizable with and without hover', async () => {
  const links = page.locator('p a');
  assert.ok(await links.count() >= 3, 'expected a tagline link and two version-warning links');
  for (const link of await links.all()) {
    await page.mouse.move(0, 0);
    const decoration = () => link.evaluate(el => getComputedStyle(el).textDecorationLine);
    const text = await link.innerText();
    assert.match(await decoration(), /underline/, text);
    await link.hover();
    assert.match(await decoration(), /underline/, `${text} on hover`);
  }
});

for (const [name, selector] of [
  ['report tagline', 'header p.gray'],
  ['current-week marker', '#awards thead .orange'],
  ['outdated-version warning', 'footer p.red']
]) {
  test(`${name} has sufficient text contrast`, async () => {
    const target = page.locator(selector);
    assert.equal(await target.count(), 1, `missing ${name} in the report`);
    assert.ok(await target.isVisible(), `${name} is hidden`);
    await page.mouse.move(0, 0);
    const result = await page.evaluate(
      scope => axe.run(document.querySelector(scope), { runOnly: ['color-contrast'] }),
      selector
    );
    assert.deepEqual(result.violations.map(rule => rule.nodes.map(node => node.failureSummary)), []);
    assert.deepEqual(result.incomplete.map(rule => rule.id), []);
    assert.ok(result.passes.some(rule => rule.id === 'color-contrast'), `no contrast measurement for ${name}`);
  });
}
