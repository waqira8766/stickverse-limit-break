import { chromium } from 'playwright';
const url=process.argv[2]??'http://127.0.0.1:5173/?quality=low&scale=0.35&renderOnce=1&p1=goku&p2=vegeta';
const out=process.argv[3]??'screenshots/freeze.png';
const browser=await chromium.launch({args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage','--no-sandbox']});
const page=await browser.newPage({viewport:{width:1280,height:720},deviceScaleFactor:1});
const logs=[]; page.on('console',m=>logs.push(`[${m.type()}] ${m.text()}`)); page.on('pageerror',e=>logs.push('[pageerror] '+e.message));
await page.goto(url,{waitUntil:'domcontentloaded',timeout:120000});
await page.waitForTimeout(45000);
try{ console.log('SNAP', await Promise.race([page.evaluate(()=>window.STICKVERSE?.snapshot?.()), new Promise(r=>setTimeout(()=>r('timeout'),15000))])); }catch(e){console.log('evalerr',e.message)}
await page.screenshot({path:out,timeout:180000});
console.log('shot',out); console.log(logs.slice(-20).join('\n'));
await browser.close();
