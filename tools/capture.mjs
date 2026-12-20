import { chromium } from 'playwright';
const url = process.argv[2] ?? 'http://127.0.0.1:5173/?quality=low&scale=0.5&renderEvery=900&p1=goku&p2=vegeta';
const out = process.argv[3] ?? 'screenshots/capture.png';
const waitMs = Number(process.argv[4] ?? 14000);
const browser = await chromium.launch({ args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage','--no-sandbox'] });
const page = await browser.newPage({ viewport:{width:1280,height:720}, deviceScaleFactor:1 });
const logs=[];
page.on('console', m=>{ if(m.type()==='error'||m.type()==='warning') logs.push(`[${m.type()}] ${m.text()}`); });
page.on('pageerror', e=>logs.push('[pageerror] '+e.message+'\n'+(e.stack??'').split('\n').slice(0,3).join('\n')));
await page.goto(url,{waitUntil:'domcontentloaded',timeout:120000});
await page.waitForTimeout(waitMs);
try {
  await Promise.race([
    page.waitForFunction(()=>Boolean(window.STICKVERSE), null, {timeout:45000}),
    new Promise((_,rej)=>setTimeout(()=>rej(new Error('no debug api')),45000))
  ]);
  const snap = await page.evaluate(()=>window.STICKVERSE?.snapshot?.());
  console.log('SNAP', JSON.stringify(snap));
  await page.evaluate(()=>window.STICKVERSE?.game?.debugPauseRender(true));
  await page.waitForTimeout(800);
} catch(e) { console.log('WAITERR', e.message); }
await page.screenshot({path:out, timeout:120000});
console.log('SHOT', out);
console.log(logs.slice(0,20).join('\n'));
await browser.close();
