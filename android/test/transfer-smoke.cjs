// Run after compiling the Java tests into android/build/tests and building web-assets.
const assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const {createInterface}=require('node:readline');
const path=require('node:path');
const {once}=require('node:events');
const {chromium,webkit}=require('playwright-core');

async function verify() {
  const browser=process.argv.includes('--webkit') ? await webkit.launch({headless:true})
    : await chromium.launch({channel:'chrome',headless:true});
  const work=path.resolve(__dirname,'../build');
  const sample=path.join(work,'health-synthetic.zip');
  const child=spawn('java',['-cp',path.join(work,'tests'),'com.health.personalintel.HealthArchiveTest',
    sample,path.join(work,'web-assets','sender.html')],{stdio:['ignore','pipe','inherit']});
  const exit=once(child,'exit');
  const lines=createInterface({input:child.stdout});
  try {
    const [url]=await Promise.race([once(lines,'line'),exit]);
    assert.match(url,/^http:\/\/127\.0\.0\.1:\d+\/[\w-]+#[\w-]{43}$/);
    const page=await browser.newPage({viewport:{width:375,height:740},isMobile:true,hasTouch:true});
    const errors=[],frames=[];
    page.on('pageerror',e=>errors.push(e.message));
    page.on('request',r=>{
      if(r.method()==='POST') frames.push([r.url(),r.postDataBuffer()?.length]);
    });
    await page.goto(url);
    assert.equal(await page.evaluate(()=>location.hash),'');
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    assert.equal(await page.evaluate(async()=>{
      const response=await fetch(location.pathname+'/0',{method:'POST',body:new Uint8Array(50),
        headers:{'X-Archive-Size':'22'}});
      return response.status;
    }),404);
    frames.length=0;
    const [chooser]=await Promise.all([page.waitForEvent('filechooser'),page.locator('#select').tap()]);
    await chooser.setFiles(sample);
    await page.locator('#heading').filter({hasText:'文件已送达'}).waitFor({timeout:15000});
    assert.deepEqual(errors,[]);
    assert.equal(frames.length,3);
    if(frames[0][1]!=null) assert.equal(frames[0][1],1024*1024+28);
    frames.forEach(([path],i)=>assert.equal(path,url.split('#')[0]+'/'+i));
    assert.equal((await exit)[0],0);
    console.log('Encrypted transfer passed (3 frames, ZIP and daily metrics verified)');
  } finally {lines.close();child.kill();await browser.close();}
}
verify().catch(e=>{console.error(e);process.exitCode=1;});
