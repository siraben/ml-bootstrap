// Run against the locally served site. Observe the guest console, not just the UI.
const { chromium } = require(process.env.PLAYWRIGHT_CORE || 'playwright-core');

async function test() {
  const seed = process.argv.includes('--stage0');
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  try {
    const page = await browser.newPage();
    page.on('pageerror', error => console.error(error));
    await page.addInitScript(() => {
      const decoder = new TextDecoder();
      window.output = '';
      Object.defineProperty(window, 'Terminal', {
        configurable: true,
        set(Terminal) {
          const write = Terminal.prototype.write;
          Terminal.prototype.write = function (data, callback) {
            window.output += typeof data === 'string' ? data : decoder.decode(data, {stream: true});
            return write.call(this, data, callback);
          };
          Object.defineProperty(window, 'Terminal', { value: Terminal });
        },
      });
    });
    const url = process.env.DEMO_URL || 'http://127.0.0.1:8000/';
    await page.goto(url + (seed ? '?stage0' : ''));
    await page.click('#start');
    await page.waitForFunction(() => /Bootstrap exit: \d+/.test(window.output), null,
      { timeout: seed ? 7200000 : 120000, polling: 1000 });
    const output = await page.evaluate(() => window.output);
    console.log(output.slice(-1200));
    if (!output.includes('Bootstrap exit: 0') || !output.includes('compiled program returned 42.') ||
        (seed && !output.includes('all six tool hashes verified.'))) {
      throw Error('guest bootstrap failed');
    }
  } finally {
    await browser.close();
  }
}

test().catch(error => { console.error(error); process.exitCode = 1; });
