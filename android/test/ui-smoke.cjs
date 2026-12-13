// Optional integration check. Run with playwright-core and Chrome installed.
// Intercept all requests inside an isolated context. Native bridge double is confined to this test.
const { chromium } = require('playwright-core');
const assert = require('node:assert/strict');
const path = require('node:path');

async function verify(browser, width, dark) {
  const page = await browser.newPage({viewport:{width,height:780},isMobile:true,hasTouch:true,
    colorScheme:dark?'dark':'light',locale:'zh-CN'});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(4600);
  await page.route('**/*',router=>{
    const url = new URL(router.request().url());
    if(url.origin!=='https://local.test' || !/^\/[a-z-]+\.(html|mjs|css)$/.test(url.pathname)) return router.abort();
    const contentType = url.pathname.endsWith('.mjs')?'text/javascript':url.pathname.endsWith('.css')?'text/css':'text/html';
    if(url.pathname==='/qr.mjs') return router.fulfill({
      path:path.join(__dirname,'../web/node_modules/qrcode-generator/dist/qrcode.mjs'),contentType});
    return router.fulfill({path:path.join(__dirname,'../app/src/main/assets',url.pathname.slice(1)),contentType});
  });
  await page.addInitScript(()=>{
    window.Journal={
      save:s=>{ if(window.fail) return false; localStorage.setItem('test',s); return true; },
      load:()=>localStorage.getItem('test') || '',
      dark:enabled=>window.isDark=enabled,
      keyStatus:()=>'未设置',
      setupKey:()=>window.receiveFile('keyState','仅本次'),
      analyze:text=>{window.sent=text;},
      cancelAnalysis:()=>window.cancelled=true,
      receiveApple:()=>window.receiveFile('appleUrl','http://127.0.0.1:17712/synthetic#'+'x'.repeat(43)),
      stopApple:()=>window.stopped=true,
      notices:()=>window.receiveFile('notices','Synthetic license'),
      choose:isTable=>{if(!isTable) window.receiveFile('图片','image-1');},
      discard:id=>window.discarded=id
    };
  });
  const cmd=(name,arg)=>page.locator('button[data-cmd="'+name+'"]'+(arg!==undefined?'[data-arg="'+arg+'"]':'')).first().click();
  const choose=(key,value)=>page.locator('[data-field="'+key+'"][data-arg="'+value+'"]').first().click();
  const fill=(key,value)=>page.locator('[data-input="'+key+'"]').fill(value);
  const read=()=>page.evaluate(()=>JSON.parse(window.Journal.load()));
  const fits=async()=>{
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth &&
      [...document.querySelectorAll('main,.sheet,.sheet-body')].every(el=>el.scrollWidth<=el.clientWidth+1)));
  };
  try {
    await page.goto('https://local.test/index.html');
    await page.locator('.hero').waitFor();
    await fits();
    assert.equal(await page.evaluate(()=>window.isDark),dark);
    await cmd('check'); await choose('mood','很舒适'); await choose('tags','专注');
    await cmd('save'); await page.reload();
    await page.locator('.hero').getByText('很舒适',{exact:true}).waitFor();
    await cmd('symptom'); await choose('name','头痛'); await choose('severity','3'); await fits();
    await cmd('save'); assert.equal((await read()).symptoms[0].severity,3);
    await cmd('med'); await fill('name','测试记录'); await choose('frequency','每日一次'); await cmd('active','false');
    await cmd('save'); assert.equal((await read()).meds[0].active,false);
    await cmd('metric','steps'); await choose('steps','8000'); await cmd('metricKey','sleepTotalMins');
    await choose('sleepTotalMins','420'); await cmd('save');
    await cmd('metric','steps'); await fill('steps','9300'); await cmd('save');
    const [day] = Object.values((await read()).days);
    assert.equal(day.steps,9300); assert.equal(day.sleepTotalMins,420);
    await cmd('record'); await choose('kind','体检报告'); await cmd('choose'); await cmd('close');
    await cmd('confirm'); assert.equal(await page.evaluate(()=>window.discarded),'image-1');
    for(const value of ['5','6']) {
      await cmd('record'); await choose('kind','检验单'); await cmd('addLab');
      await choose('labs.0.name','尿酸'); await fill('labs.0.value',value); await choose('labs.0.unit','mg/dL');
      await choose('labs.0.flag','偏高'); await fits(); await cmd('save');
    }
    await cmd('tab','records'); await fill('query','尿酸'); await cmd('filter','有标记'); await fits();
    assert.equal(await page.locator('#results .row').count(),2);
    await cmd('labs'); await page.locator('[data-plot="labs"]').waitFor(); await cmd('close');
    await cmd('tab','trend'); await cmd('import');
    await page.evaluate(date=>window.receiveFile('table','date,steps\n'+date+',1000'),day.date);
    await cmd('save'); assert.equal((await read()).days[day.date].sleepTotalMins,420);
    await page.locator('[data-plot="days"]').click(); await fits();
    await cmd('report'); await cmd('save'); assert.equal((await read()).reports.length,1);
    await cmd('import'); await fits(); await cmd('scan');
    await page.waitForFunction(()=>document.querySelector('#qr')?.width>300);
    await fits();
    await page.evaluate(()=>window.receiveFile('appleProgress','47'));
    await page.getByText('已接收 47%').waitFor();
    await page.evaluate(date=>window.receiveFile('appleRows',JSON.stringify([{date,steps:4433}])),day.date);
    await cmd('applePeriod','30'); await fits();
    assert.equal((await read()).days[day.date].steps,1000);
    await cmd('save'); assert.equal((await read()).days[day.date].steps,4433);
    await cmd('ai'); await cmd('setupKey'); await cmd('aiPeriod','30'); await fits();
    const preview=await page.locator('.summary').textContent();
    assert.doesNotMatch(preview,/头痛|尿酸|测试记录/);
    await cmd('aiToggle','symptoms');
    const actual=await page.locator('.summary').textContent();
    assert.match(actual,/头痛/);
    await cmd('analyze'); assert.equal(await page.evaluate(()=>window.sent),actual);
    await page.evaluate(()=>window.receiveFile('aiCancel',''));
    await cmd('analyze'); await page.evaluate(()=>window.receiveFile('aiError','API 已达上限'));
    await page.getByText('API 已达上限').waitFor();
    await cmd('analyze'); await page.evaluate(()=>window.receiveFile('aiAnswer','<img src=x>观察趋势'));
    await page.getByText('<img src=x>观察趋势').waitFor();
    assert.equal(await page.locator('.sheet img').count(),0);
    await cmd('save'); assert.equal((await read()).reports[0].analysis,true);
    await cmd('ai'); await cmd('setupKey'); await cmd('analyze'); await cmd('close');
    assert.equal(await page.evaluate(()=>window.cancelled),true);
    await cmd('tab','profile'); await cmd('profile'); await choose('goals','体检指标');
    await choose('height','170'); await choose('weight','70'); await fill('extra.allergies','测试');
    await choose('family','高血压');
    await fits(); await cmd('save'); assert.deepEqual((await read()).profile.allergies,['测试']);
    await cmd('theme','深色'); assert.ok(await page.evaluate(()=>window.isDark));
    await cmd('privacy'); await cmd('notices'); await page.getByText('Synthetic license').waitFor();
    await cmd('close'); await cmd('close');
    await cmd('meds'); await page.locator('.sheet-body .row').first().click();
    await cmd('delete'); await cmd('confirm'); await cmd('close'); assert.equal((await read()).meds.length,0);
    await cmd('tab','today'); await cmd('check'); await choose('mood','有点累');
    await page.evaluate(()=>{window.fail=true;}); await cmd('save');
    await page.getByText(/保存失败/).waitFor();
    assert.equal((await read()).checkins[day.date].mood,'很舒适');
    await page.evaluate(()=>window.goBack()); await cmd('confirm'); await fits();
    assert.deepEqual(errors,[]);
    console.log('PASS',width,dark?'dark':'light');
  } catch(e) {
    console.error('Page errors',errors);
    await page.screenshot({path:path.join(__dirname,'../build/ui-error.png')});
    throw e;
  } finally { await page.close(); }
}

(async()=>{
  const browser = await chromium.launch({channel:'chrome',headless:true});
  try {
    await verify(browser,320,false);
    await verify(browser,400,true);
  } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exitCode=1;});
