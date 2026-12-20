import { chromium } from 'playwright';
const browser = await chromium.launch({ args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage','--no-sandbox'] });
const page = await browser.newPage({ viewport:{width:960,height:540}, deviceScaleFactor:1 });
const logs=[]; page.on('console',m=>{ if(m.type()!=='debug') logs.push(`[${m.type()}] ${m.text()}`)}); page.on('pageerror',e=>logs.push('[err] '+e.message));
await page.goto('http://127.0.0.1:5173/?closeup=1&quality=low&scale=0.7',{waitUntil:'domcontentloaded',timeout:60000});
await page.waitForTimeout(9000);
await page.screenshot({path:'screenshots/checkpoint-02-closeup.png',timeout:120000});
console.log(logs.slice(0,20).join('\n'));
await browser.close();
