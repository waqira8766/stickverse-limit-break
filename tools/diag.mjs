import { chromium } from 'playwright';
const url = process.argv[2] ?? 'http://127.0.0.1:5173/?quality=low&scale=0.4&renderEvery=1200&p1=goku&p2=vegeta';
const browser = await chromium.launch({ args:['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--disable-dev-shm-usage','--no-sandbox'] });
const page = await browser.newPage({ viewport:{width:800,height:450} });
const logs=[];
page.on('console', m=>logs.push(`[${m.type()}] ${m.text()}`));
page.on('pageerror', e=>logs.push('[pageerror] '+e.message+'\n'+(e.stack??'').split('\n').slice(0,4).join('\n')));
page.on('requestfailed', r=>logs.push('[reqfail] '+r.url()+' '+r.failure()?.errorText));
await page.goto(url,{waitUntil:'domcontentloaded',timeout:60000});
await page.waitForTimeout(12000);
console.log('LOGS\n'+logs.slice(0,40).join('\n'));
try {
 const state = await Promise.race([page.evaluate(()=>({debug:Boolean(window.STICKVERSE), boot:document.getElementById('boot-screen')?.innerText, body:document.body.innerText.slice(0,300)})), new Promise(r=>setTimeout(()=>r('eval-timeout'),10000))]);
 console.log('STATE',JSON.stringify(state));
} catch(e){console.log('EVALERR',e.message)}
await browser.close();
