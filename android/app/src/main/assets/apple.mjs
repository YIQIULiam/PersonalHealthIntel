import { html, icon, action, segments } from './ui.mjs';
import { shift } from './journal.mjs';

export function applePanel(m) {
  if(m.error) return html`<p role="alert" class="issue">${m.error}</p>
    ${action('scan','重新生成二维码','primary wide')}
    ${action('appleFile','选择本机 ZIP','soft wide')}`;
  if(m.progress!=null) return html`<div class="ai-wait">
    <span class="ai-glyph">${icon('download',28)}</span>
    <h2>${m.progress===100?'正在解析健康记录':'已接收 '+m.progress+'%'}</h2>
    ${m.progress!==100 && html`<progress value="${m.progress}" max="100"></progress>`}
    <p class="hint">请保持页面打开，数据较多时需要一些时间。解析成功后可预览和确认。</p></div>`;
  if(m.waiting) return html`<div class="qr-area">
    <h2>用 iPhone 相机扫码</h2>
    <p class="hint">两台手机连接同一可信 Wi-Fi，保持本页打开。</p>
    ${m.qr ? html`<canvas id="qr" role="img" aria-label="用于接收 Apple 健康 ZIP 的一次性二维码"></canvas>
    <b>5 分钟内开始传输 · 仅限一次</b>` : html`<p>正在建立连接…</p>`}
    <p class="hint">请勿分享二维码。页面通过局域网 HTTP 打开，ZIP 在浏览器内分块加密。勿在公共网络使用。</p></div>
    ${action('scan','刷新二维码','soft wide')}
    ${action('appleFile','改选本机 ZIP','soft wide')}`;
  return html`<div class="apple-start"><div class="between"><strong>Apple 健康</strong>${icon('heart',23)}</div>
    <p>在 iPhone 的「健康」点头像 → 导出所有健康数据 → 存储到文件。扫码后选取 ZIP，无需解压。</p>
    ${action('scan',html`${icon('qr',20)}生成接收二维码`,'primary wide')}
    ${action('appleFile','选择本机健康 ZIP','soft wide')}</div>`;
}
export async function drawCode(url,canvas) {
  const {default:encode}=await import('./qr.mjs');
  const code=encode(0,'M');
  code.addData(url,'Byte'); code.make();
  const n=code.getModuleCount(),dim=(n+8)*8;
  canvas.width=canvas.height=dim;
  const ctx=canvas.getContext('2d');
  ctx.fillStyle='white';ctx.fillRect(0,0,dim,dim);ctx.fillStyle='#0b2021';
  for(let y=0;y<n;y++) for(let x=0;x<n;x++) if(code.isDark(y,x)) ctx.fillRect((x+4)*8,(y+4)*8,8,8);
}

export function appleRange(m) {
  const all=m.appleRows;
  return html`<div class="group"><h3>Apple 健康 · 选择导入范围</h3>
    ${segments('applePeriod',[[0,'全部'],[30,'30 天'],[90,'90 天'],[365,'一年']],m.period)}
    <p class="hint">按今天回溯。共解析 ${all.length} 天，优先采用手表来源。数据可能与「健康」显示的合并结果不同。</p></div>`;
}
export function selectApple(m,s,period) {
  const all=m.appleRows;
  const start=period ? shift(s.today,1-period):'';
  const subset=all.filter(row=>row.date>=start && row.date<=s.today);
  if(!subset.length) throw Error('这一时间段没有数据，请改选其他范围');
  m.period=period;
  m.rows=subset;
}
