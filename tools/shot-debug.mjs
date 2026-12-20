import { chromium } from 'playwright';
const browser = await chromium.launch({ args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage','--no-sandbox'] });
const page = await browser.newPage({ viewport:{width:960,height:540}, deviceScaleFactor:1 });
const logs=[];
page.on('console', m=>logs.push(`[${m.type()}] ${m.text()}`));
page.on('pageerror', e=>logs.push(`[pageerror] ${e.stack||e.message}`));
page.on('requestfailed', r=>logs.push(`[reqfail] ${r.url()} ${r.failure()?.errorText}`));
const t0=Date.now();
await page.goto('http://127.0.0.1:5173/', {waitUntil:'domcontentloaded', timeout:60000});
console.log('goto', Date.now()-t0);
await page.waitForTimeout(15000);
console.log('waited', Date.now()-t0);
const info=await Promise.race([
 page.evaluate(()=>({ boot: document.getElementById('boot-screen')?.className, canvas: {w:document.querySelector('canvas')?.width,h:document.querySelector('canvas')?.height}, gl: !!document.querySelector('canvas')?.getContext('webgl2') })),
 new Promise(r=>setTimeout(()=>r('eval-timeout'), 20000))
]);
console.log('info', info);
await page.screenshot({path:'screenshots/preview-02.png', timeout:120000});
console.log('shot done', Date.now()-t0);
console.log(logs.slice(0,30).join('\n'));
await browser.close();
