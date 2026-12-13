import { gcm } from '@noble/ciphers/aes.js';

const el=id=>document.getElementById(id);
const file=el('file'), hint=el('message'), bar=el('progress'), label=el('select');
const fragment=location.hash.slice(1);
history.replaceState(null,'',location.pathname);
function finish(title, detail) {
  label.hidden=true;
  el('heading').textContent=title;
  hint.textContent=detail;
}
if (!/^[A-Za-z0-9_-]{43}$/.test(fragment)) {
  finish('请重新扫码','打开 OPPO 上的接收页面，用 iPhone 相机重新扫描二维码。');
} else {
  const key=Uint8Array.from(atob(fragment.replace(/-/g,'+').replace(/_/g,'/')+'='),c=>c.charCodeAt(0));
  file.addEventListener('change',async()=>{
    const zip=file.files[0];
    if (!zip) return;
    if (!zip.name.toLowerCase().endsWith('.zip') || zip.size<22 || zip.size>1024**3) {
      hint.textContent='请选择「健康」导出的原始 ZIP，文件上限 1 GB。';
      file.value='';
      return;
    }
    label.hidden=true;
    bar.hidden=false;
    try {
      const block=1024*1024;
      for (let start=0,index=0;start<zip.size;start+=block,index++) {
        hint.textContent='传输中，请保持两台手机亮屏。';
        const bytes=new Uint8Array(await zip.slice(start,start+block).arrayBuffer());
        if (index===0 && (bytes[0]!==80 || bytes[1]!==75)) throw Error();
        const path=location.pathname+'/'+index;
        const aad=new TextEncoder().encode(path+'/'+zip.size);
        const nonce=crypto.getRandomValues(new Uint8Array(12));
        const encrypted=gcm(key,nonce,aad).encrypt(bytes);
        const body=new Uint8Array(encrypted.length+12);
        body.set(nonce);body.set(encrypted,12);
        const abort=new AbortController();
        const timeout=setTimeout(()=>abort.abort(),60000);
        try {
          const result=await fetch(path,{method:'POST',body,cache:'no-store',credentials:'omit',
            redirect:'error',signal:abort.signal,headers:{'X-Archive-Size':String(zip.size),'Content-Type':'application/octet-stream'}});
          if (!result.ok) throw Error();
        } finally { clearTimeout(timeout); }
        bar.value=(start+bytes.length)/zip.size;
        el('heading').textContent='已发送 '+Math.floor(bar.value*100)+'%';
      }
      finish('文件已送达','请回到 OPPO 查看解析结果，核对后点「确认导入」。可以关闭此页面。');
    } catch {
      finish('传输未确认','请先查看 OPPO 上的状态。如果尚未收到文件，请刷新二维码后重新扫描。');
    } finally { key.fill(0); file.value=''; }
  });
}
