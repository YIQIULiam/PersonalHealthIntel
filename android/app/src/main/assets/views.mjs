import { html, icon, action, ribbon, section, link, segments, field, dayPicker } from './ui.mjs';
import { range, weekDay, pretty, hasEntry, display, metrics, recentSeries, average, kinds, flagged, bmi, labHistory, recordFiles } from './journal.mjs';

const tabs = [['today','今天'],['trend','趋势'],['records','病历'],['profile','我的']];
const tiles = [['symptom','记症状'],['med','记用药'],['record','存病历'],['watch','录数据']];
const metricsShown = ['sleepTotalMins','steps','restingHeartRate','hrvMs'];

export function renderPage(j, s) {
  const title = tabs.find(([key]) => key === s.tab)[1];
  const view = {today:home, trend:trends, records:archive, profile}[s.tab];
  const hr = new Date().getHours();
  const greeting = hr < 5 ? '夜深了' : hr < 11 ? '早上好' : hr < 14 ? '中午好' : hr < 18 ? '下午好' : '晚上好';
  const heading = s.tab === 'today' ? (s.day === s.today ? greeting : pretty(s.day)) : title;
  return html`<main>
    <header>
      <div><div class="eyebrow">${s.tab === 'today' ? pretty(s.today)+'  ·  星期'+weekDay(s.today) : '智健档案'}</div>
        <h1>${heading}${s.tab==='today' && s.day === s.today && j.profile.name ? '，'+j.profile.name : ''}</h1>
      </div>
      ${s.tab === 'today' ? html`<div class="header-tools">
        ${action('privacy', html`${icon('safe',16)}隐私`, 'secure')}
        <label class="round">${icon('calendar',21)}<input aria-label="选择日期" type="date" data-input="viewDate" max="${s.today}" value="${s.day}" min="1900-01-01"></label>
      </div>` : s.tab==='trend' ? action('import',html`${icon('download',17)}导入数据`,'soft')
      : s.tab==='records' ? action('record',html`${icon('plus',17)}新病历`,'soft')
      : html`<button class="round" aria-label="隐私与存储" data-cmd="privacy">${icon('safe')}</button>`}
    </header>
    ${view(j,s)}
  </main>
  <nav aria-label="底部导航"><div>${tabs.map(([key,name])=>html`
    <button data-cmd="tab" data-arg="${key}" aria-current="${key === s.tab ? 'page' : 'false'}">
      <span>${icon(key,22)}</span>${name}
    </button>`)}</div></nav>`;
}

function home(j,s) {
  const day = s.day;
  const week = range(day < range(s.today,7)[0] ? day : s.today,7);
  const marked = j.checkins[day];
  const entries = [
    ...j.symptoms.filter(i=>i.date===day).map(symptomRow),
    ...j.meds.filter(i=>i.date===day).map(medRow),
    ...j.records.filter(i=>i.date===day).map(recordRow)
  ];
  return html`
    <div class="week">${week.map(d=>html`
      <button data-cmd="date" data-arg="${d}" aria-label="${pretty(d)}" aria-pressed="${String(d===day)}">
        <span>${d===s.today?'今':weekDay(d)}</span><b>${+d.slice(-2)}</b>
        <i class="${hasEntry(j,d)?'has':''}"></i>
      </button>`)}</div>
    ${day !== s.today && html`<div class="past"><span>正在查看 ${day}</span>${link('date','回到今天',s.today)}</div>`}
    <button class="hero" data-cmd="check">
      <canvas id="orbit" width="720" height="720" aria-hidden="true"></canvas>
      <span class="overline">${icon('pulse',19)} ${day===s.today?'今日':'当日'}状态</span>
      <strong>${marked?.mood || '感觉怎么样？'}</strong>
      <span class="caption">${marked?.tags?.join(' · ') || (marked?'已记录当天感受':'花几秒，记下此刻感受')}</span>
      <span class="cta">${marked?'修改状态':'记录状态'}${icon('next',17)}</span>
    </button>
    <div class="actions">${tiles.map(([key,label])=>action(key=== 'watch'?'metric':key,
      html`<span class="tile ${key}">${icon(key,25)}</span>${label}`,'quick'))}</div>
    <div class="panel insights">${ribbon('AI 健康分析','spark','GPT-6.3 Astra · 先预览再发送','ai')}</div>
    ${section('身体数据',link('import','从 iPhone 或手环导入'))}
    <div class="grid">${metricsShown.map(key=> {
      const [label,,pic] = metrics[key];
      const val = j.days[day]?.[key];
      return html`<button class="metric" data-cmd="metric" data-arg="${key}">
        <span class="metric-title"><span class="${pic}">${icon(pic,19)}</span>${label}${icon(val==null?'plus':'diagonal',16)}</span>
        ${val==null ? html`<span class="placeholder">点击记录</span>` :
          html`<strong>${display(key,val)}</strong>`}
      </button>`;
    })}</div>
    ${section(day===s.today?'今天的记录':'当日记录',link('history','全部记录'))}
    <div class="panel">
    ${marked && ribbon(marked.mood,'smile',marked.tags?.join(' · '),'check')}
    ${j.days[day] && ribbon('身体数据','watch',metricSummary(j.days[day]),'metric')}
    ${entries}
    ${!hasEntry(j,day) && html`<p class="empty">当天还没有记录</p>`}
    </div>
    ${j.meds.some(i=>i.active) && day===s.today && html`${section('正在使用',link('med','添加'))}<div class="panel">${j.meds.filter(m=>m.active).map(medRow)}</div>`}
  `;
}
export function metricSummary(m) {
  return Object.keys(metrics).filter(k=>m[k]!=null).map(k=>metrics[k][0]+' '+display(k,m[k])).join(' · ');
}
export const symptomRow = item => ribbon(item.name,'symptom',[item.date,item.part,item.duration].filter(Boolean).join(' · '),'symptom',item.id,html`<span class="note">${item.severity}/10</span>`);
export const medRow = item => ribbon(item.name,'med',[item.dose,item.frequency,item.date].filter(Boolean).join(' · '),'med',item.id,html`<span class="note">${item.active?'在用':'停用'}</span>`);
export const recordRow = r => {
  const files = recordFiles(r);
  const fileTag = files.length > 1 ? `${files.length} 份原件` : files[0]?.type;
  return ribbon(r.kind+(r.department ? ' · '+r.department : ''),'record',
    [r.date,fileTag,r.diagnosis,r.labs.length ? r.labs.length+' 项指标':null,r.hospital].filter(Boolean).join(' · '),'record',r.id,
    flagged(r) && html`<span class="alert">有标记</span>`);
};


export function plot(series,selected=null,interactive=false) {
  const values = series.map(e=>e.value).filter(Number.isFinite);
  if (!values.length) return html`<div class="plot-empty">${icon('trend',36)}<p>这段时间还没有数据</p></div>`;
  const min = Math.min(...values), max = Math.max(...values);
  const x = i => 6+i*308/(series.length-1);
  const y = n => max===min ? 70 : 122 - 106*(n-min)/(max-min);
  const runs = [];
  let run = [];
  series.forEach(({value},i)=>{
    if (value == null) { run=[]; return; }
    if (!run.length) runs.push(run);
    run.push([x(i),y(value)]);
  });
  const index = series.findIndex(p=>p.date===selected);
  return html`<svg viewBox="0 0 320 140" class="plot" role="img" aria-label="共 ${values.length} 个数据点"
      data-plot="${interactive?'days':'labs'}">
    <defs><linearGradient id="shade" x1="0" x2="0" y1="0" y2="1">
      <stop offset="0%" stop-color="#4ed4ac" stop-opacity=".34"/>
      <stop offset="100%" stop-color="#4ed4ac" stop-opacity="0"/>
    </linearGradient></defs>
    ${[16,69,122].map(h=>html`<path class="axis" d="M6 ${h}h308"/>`)}
    ${runs.map(points=>{
      const line = 'M'+points.map(p=>p.join(' ')).join(' L');
      return html`<path class="area" d="${line} V138 H${points[0][0]} Z"/><path d="${line}"/>`;
    })}
    ${index>=0 && html`<path class="cursor" d="M${x(index)} 4 V138"/>`}
    ${series.map(({value},i) => value!=null && html`<circle class="${i===index?'point':''}" cx="${x(i)}"
      cy="${y(value)}" r="${i===index?5:series.length>30?1.8:3.5}"/>`)}
  </svg>`;
}

function trends(j,s) {
  const series = recentSeries(j,s.key,s.today,s.count);
  const observed = series.filter(v=>v.value!=null);
  const rows = series.filter(v=>j.days[v.date]).reverse();
  const avg = average(observed);
  return html`
    ${segments('period',[7,14,30,90].map(n=>[n,n+' 天']),s.count)}
    <div class="panel chart">
      <div class="between">
        <label class="pick">${icon(metrics[s.key][2],20)}
          <select aria-label="趋势指标" data-input="series">
            ${Object.keys(metrics).map(key=>html`<option value="${key}" ${key === s.key ? 'selected' : ''}>${metrics[key][0]}</option>`)}
          </select></label>
        <span class="muted">${observed.length} 天有记录</span>
      </div>
      ${avg != null && html`<div class="average"><strong>${display(s.key,avg)}</strong> 日均</div>`}
      ${plot(series,s.selected,true)}
      <div class="between muted"><span>${pretty(series[0].date)}</span>
        ${observed.length > 1 && html`<span>最低 ${display(s.key,Math.min(...observed.map(p=>p.value)))}</span>`}
        <span>今天</span></div>
      ${avg!=null && html`<p class="selection">${s.selected ? pretty(s.selected)+' · '+display(s.key,j.days[s.selected]?.[s.key]) : '轻点图表查看单日数据'}</p>`}
      ${action('metric',html`${icon('plus',18)}添加${metrics[s.key][0]}`,'soft wide',s.key)}
    </div>
    <div class="panel">${ribbon('AI 健康分析','spark','选择指标 · 预览摘要','ai')}
      ${ribbon('生成就诊摘要','paper',`汇总近 ${s.count} 天的记录与标记`,'report')}</div>
    ${section('按日查看',link('history','全部记录'))}
    <div class="panel">${rows.length ? rows.map(({date,value})=>ribbon(pretty(date),'watch',
      value == null ? '其他指标已记录' : metrics[s.key][0]+' '+display(s.key,value),'day',date)) :
      ribbon('导入健康数据','qr','Apple 健康 ZIP、CSV 与 JSON 表格','import')}</div>`;
}

function archive(j,s) {
  return html`<div class="search">${icon('search',19)}${field('query',s.query,'搜索医院、指标或摘要','search')}</div>
    <div class="filters">${['全部','有标记',...kinds].map(k=> html`<button data-cmd="filter" data-arg="${k}"
        aria-pressed="${String(s.filter===k)}">${k}</button>`)}</div>
    ${labHistory(j.records).length>0 && html`<div class="panel">${ribbon('检验趋势','trend','对比同名、同单位的历次结果','labs')}</div>`}
    <div id="results">${archiveRows(j,s)}</div>`;
}
export function archiveRows(j,s) {
  const query = s.query.trim().toLowerCase();
  const records = j.records.filter(r=>
    (s.filter==='全部' || (s.filter==='有标记'?flagged(r):r.kind===s.filter)) &&
    [r.kind,r.hospital,r.department,r.diagnosis,r.notes,r.date,
      ...recordFiles(r).flatMap(f=>[f.label,f.name]),
      ...(r.labs||[]).map(l=>l.name)].some(str=>str?.toLowerCase().includes(query)));
  return html`${section('病历档案',html`<small>共 ${records.length} 份</small>`)}
    <div class="panel">${records.length ? records.map(recordRow) : html`<div class="empty big">
      <span class="tile record">${icon('records',28)}</span>
      <b>${j.records.length?'没有匹配的记录':'把检查单收在一起'}</b>
      <p>${j.records.length?'换个关键词或筛选条件试试':'可以直接保存图片和 PDF，稍后再补充指标。'}</p>
      ${j.records.length ? action('clear','清除筛选','soft') : action('record','添加第一份病历','primary')}
    </div>`}</div>`;
}

function profile(j) {
  const p = j.profile;
  const summary = [p.gender,p.birth ? p.birth+' 年出生':'',bmi(p) ? 'BMI '+bmi(p) : ''].filter(Boolean).join(' · ');
  return html`<button class="profile" data-cmd="profile">
    <span class="avatar">${icon('profile',30)}</span><span class="grow"><strong>${p.name||'个人档案'}</strong>
    <small>${summary || '选择健康目标和基本信息'}</small></span>${icon('diagonal',19)}</button>
    ${section('我的记录')}
    <div class="panel">
      ${ribbon('日常记录','smile',`${Object.keys(j.checkins).length} 次状态 · ${j.symptoms.length} 条症状`,'history')}
      ${ribbon('用药与补剂','med',`${j.meds.filter(m=>m.active).length} 项在用`,'meds')}
      ${ribbon('摘要与分析','paper',`已保存 ${j.reports.length} 份`,'reports')}
      ${ribbon('导入健康数据','qr',`${Object.keys(j.days).length} 天记录 · iPhone 扫码与文件`,'import')}
      ${ribbon('AI 健康分析','spark','OpenAI · 管理 API Key','ai')}
    </div>
    ${section('偏好设置')}
    <div class="panel padded"><b>外观</b>
      ${segments('theme',['跟随系统','浅色','深色'].map(n=>[n,n]),j.theme)}</div>
    <div class="panel">${ribbon('隐私与存储','safe','本机加密 · 无云端同步','privacy')}</div>
    <p class="foot">智健档案 1.2.0<br>用于整理个人健康记录，不能替代医疗诊断。</p>`;
}
