// Native food screens check (owner, 6 Dec 2026: "compare with react app screen by screen again: colour, text A to Z and menu items").
// Takes the same zarrasha.store screens at phone size (390 x 844) as the Flutter pictures, and saves the colours, words and menu items.
const { chromium, devices } = require('playwright');
const fs = require('fs');
const OUT = process.argv[2] || 'web';
fs.mkdirSync(OUT, { recursive: true });

(async () => {
  const b = await chromium.launch();
  const c = await b.newContext({ ...devices['Pixel 5'], viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  await c.addInitScript(() => {
    try {
      localStorage.setItem('zoneid', '[12,9]');
      localStorage.setItem('currentLatLng', JSON.stringify({ lat: 34.0072373, lng: 71.5409946 }));
      localStorage.setItem('location', 'Peshawar, Pakistan');
      localStorage.setItem('language', 'en');
      localStorage.setItem('cookiesConsent', 'false');
      localStorage.setItem('zr_install_later', String(Date.now()));
    } catch (e) {}
  });
  const p = await c.newPage();
  const info = {};
  const go = async (path) => {
    await p.goto('https://zarrasha.store' + path, { waitUntil: 'networkidle', timeout: 60000 }).catch(() => {});
    await p.waitForTimeout(2500);
    for (const t of ['Deny', 'Not Now', 'Not now', 'Later']) { const x = p.getByRole('button', { name: t, exact: true }); if (await x.count()) { await x.first().click().catch(() => {}); await p.waitForTimeout(400); } }
    // the website's floating WhatsApp button and install prompts are left as they are: they are part of the screen
  };
  const shot = async (name) => { await p.screenshot({ path: `${OUT}/${name}.png` }); };
  const words = async () => p.evaluate(() => {
    const out = [];
    const seen = new Set();
    document.querySelectorAll('body *').forEach(e => {
      if (e.children.length || !e.offsetParent) return;
      const t = (e.textContent || '').trim().replace(/\s+/g, ' ');
      if (!t || t.length > 80 || seen.has(t)) return; seen.add(t);
      const s = getComputedStyle(e); let bg = 'transparent', q = e;
      while (q && (bg === 'transparent' || bg === 'rgba(0, 0, 0, 0)')) { bg = getComputedStyle(q).backgroundColor; q = q.parentElement; }
      out.push({ t, color: s.color, bg, size: s.fontSize, weight: s.fontWeight, family: s.fontFamily.split(',')[0] });
    });
    const inp = [...document.querySelectorAll('input,textarea')].map(i => ({ placeholder: i.placeholder, value: i.value }));
    return { out, inp };
  });

  await go('/home');
  info.home = await words();
  info.homeLinks = await p.evaluate(() => [...document.querySelectorAll('a[href]')].map(a => [(a.innerText || a.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' '), a.getAttribute('href')]).filter(x => x[0] && x[0].length < 40));
  info.homeButtons = await p.evaluate(() => [...document.querySelectorAll('button')].map(b => (b.innerText || b.getAttribute('aria-label') || '').trim().replace(/\s+/g, ' ')).filter(Boolean));
  const H = await p.evaluate(() => document.documentElement.scrollHeight);
  for (const [i, y] of [[0, 0], [1, 640], [2, 1280], [3, 1920]]) {
    await p.evaluate(yy => window.scrollTo(0, yy), y); await p.waitForTimeout(900);
    await shot('1-home-' + 'abcd'[i]);
  }
  info.homeHeight = H;
  // the menu (≡) at the top
  await p.evaluate(() => window.scrollTo(0, 0)); await p.waitForTimeout(500);
  const before = await p.evaluate(() => document.body.innerText);
  const btns = await p.$$('header button, button[aria-label*="menu" i], [class*="menu" i] button');
  let opened = false;
  for (const bt of btns) {
    const box = await bt.boundingBox(); if (!box || box.x < 280 || box.y > 80) continue;
    await bt.click().catch(() => {}); await p.waitForTimeout(1200); opened = true; break;
  }
  if (opened) {
    await shot('6-menu');
    const after = await p.evaluate(() => document.body.innerText);
    info.menu = after.split('\n').map(s => s.trim()).filter(s => s && !before.includes(s));
    info.menuAll = await words();
    info.menuLinks = await p.evaluate(() => [...document.querySelectorAll('a[href]')].map(a => [(a.innerText || '').trim().replace(/\s+/g, ' '), a.getAttribute('href')]).filter(x => x[0] && x[0].length < 40));
    for (const t of ['Categories', 'Restaurants', 'Cuisines']) {
      const el = p.getByText(t, { exact: true }).last();
      const b0 = await p.evaluate(() => document.body.innerText);
      await el.click().catch(() => {}); await p.waitForTimeout(800);
      const a0 = await p.evaluate(() => document.body.innerText);
      info['menu_' + t] = a0.split('\n').map(x => x.trim()).filter(x => x && !b0.includes(x)).slice(0, 40);
      await shot('6-menu-' + t.toLowerCase());
      await el.click().catch(() => {}); await p.waitForTimeout(500);
    }
    await p.keyboard.press('Escape').catch(() => {});
  }

  await go('/cuisines/6?name=Biryani'); await shot('2-cuisine-list'); info.cuisine = await words();
  await go('/categories'); await shot('3-categories'); info.categories = await words();
  await go('/category/3?name=Burgers'); await shot('7-category-burgers'); info.category = await words();
  await go('/cuisines'); await shot('8-cuisines'); info.cuisinesPage = await words();
  await go('/search?query=pizza'); await shot('4-search-foods'); info.search = await words();
  const rt = p.getByText('Restaurants', { exact: true });
  if (await rt.count()) { await rt.last().click().catch(() => {}); await p.waitForTimeout(2500); await shot('5-search-restaurants'); }
  // stage 3 (owner, 11 Dec 2026): the same two restaurants as the app pictures
  try {
    const F = process.env.PICKS || '';
    const pk = JSON.parse(fs.readFileSync(F + '/picks.json', 'utf8'));
    const slug = (id) => { try { const d = JSON.parse(fs.readFileSync(F + '/_restaurants_details_' + id + '.json', 'utf8')); return d.slug || id; } catch (e) { return id; } };
    await go('/restaurant/' + slug(pk.form)); await p.waitForTimeout(2000); await shot('9-form-a-signed-out'); info.form = await words();
    await go('/restaurant/' + slug(pk.menu)); await p.waitForTimeout(2500); await shot('10-menu-a'); info.menuPage = await words();
    await p.evaluate(() => window.scrollTo(0, 500)); await p.waitForTimeout(900); await shot('10-menu-b');
  } catch (e) { console.log('restaurant pages', e.message); }
  fs.writeFileSync(`${OUT}/web-words.json`, JSON.stringify(info, null, 1));
  await b.close();
})();
