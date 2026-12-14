import { metrics, range, average, display, moods, shift, recordFiles } from './journal.mjs';
import { html, action, segments, icon } from './ui.mjs';

const options = {body:'身体指标',mood:'感受分布',symptoms:'症状',records:'病历与处方',labs:'检验值',meds:'用药',profile:'基础体征'};
const maskPii=value=>String(value ?? '').replace(/[\r\n]+/g,' ')
  .replace(/sk-[A-Za-z0-9_.-]{10,}|[^\s@]+@[^\s@]+|\d{7,}[\dXx]*/g,'[已隐藏]');
const safe=value=>maskPii(value).slice(0,72);
const safeLong=value=>maskPii(value).slice(0,180);
const seriesMean=(points,key)=>{
  const valid=points.filter(p=>Number.isFinite(p.value));
  return valid.length ? display(key,average(valid))+'（'+valid.length+' 天）':'缺测';
};

// Build only from allowlisted fields. No names, notes, provider names, file IDs, dates or attachments.
export function analysisInput(j,end,count,selected) {
  const dates=range(end,count), lines=[];
  const within=item=>item.date>=dates[0] && item.date<=end;
  if(selected.includes('body')) {
    for(const [key,[name]] of Object.entries(metrics)) {
      const series=dates.map(day=>({value:j.days[day]?.[key]}));
      const values=series.map(p=>p.value).filter(Number.isFinite);
      if(!values.length) continue;
      const half=Math.floor(count/2);
      const trend='前 '+half+' 天 '+seriesMean(series.slice(0,half),key)+'，后 '+(count-half)+' 天 '+seriesMean(series.slice(half),key);
      lines.push(name+'均值 '+seriesMean(series,key)+'，范围 '+display(key,Math.min(...values))+' 至 '+display(key,Math.max(...values))+'。'+trend);
    }
  }
  if(selected.includes('mood')) {
    const groups=moods.map(m=>[m,dates.filter(date=>j.checkins[date]?.mood===m).length])
      .filter(([,n])=>n).map(([m,n])=>m+' '+n+' 天');
    if(groups.length) lines.push('感受　'+groups.join('，'));
  }
  const ago=item=>item.date===end?'今天':(count-1-dates.indexOf(item.date))+' 天前';
  if(selected.includes('symptoms')) {
    const symptoms=j.symptoms.filter(within);
    if(symptoms.length>15) lines.push('症状仅列最近 15 条，共 '+symptoms.length+' 条。');
    for(const row of symptoms.slice(0,15))
      lines.push('症状　'+[ago(row),safe(row.name),safe(row.part),safe(row.duration),row.severity+'/10'].filter(Boolean).join(' · '));
  }
  if(selected.includes('records')) {
    const visits=j.records.filter(within);
    if(visits.length>12) lines.push('就诊病历仅列最近 12 次，共 '+visits.length+' 次。');
    for(const r of visits.slice(0,12)) {
      const files=recordFiles(r);
      const fileLabels=[...new Set(files.map(f=>f.label||f.type).filter(Boolean))];
      const fileSummary=files.length ? '含 '+files.length+' 份单据'+(fileLabels.length?'('+fileLabels.join('/')+')':'') : '';
      const parts=[ago(r),safe(r.kind),safe(r.department),fileSummary,
        r.diagnosis ? '诊断：'+safeLong(r.diagnosis) : '',
        r.notes ? '摘要/处方：'+safeLong(r.notes) : ''].filter(Boolean);
      if(parts.length) lines.push('病历　'+parts.join(' · '));
    }
  }
  if(selected.includes('labs')) {
    const labs=j.records.filter(within).flatMap(r=>(r.labs||[]).map(l=>[ago(r),l]));
    if(labs.length>40) lines.push('检验值仅列最近 40 项，共 '+labs.length+' 项。');
    for(const [when,l] of labs.slice(0,40))
      lines.push('检验　'+[when,l.name,l.value,l.unit,l.ref?'参考 '+l.ref:'',l.flag].map(safe).filter(Boolean).join(' · '));
  }
  if(selected.includes('meds')) {
    const meds=j.meds.filter(r=>r.active && r.date<=end);
    if(meds.length>12) lines.push('在用药物仅列最近 12 项，共 '+meds.length+' 项。');
    for(const row of meds.slice(0,12))
      lines.push('在用　'+[row.name,row.dose,row.frequency].map(safe).filter(Boolean).join(' · '));
  }
  if(selected.includes('profile')) {
    const p=j.profile;
    const values=[p.birth && '约 '+(Number(end.slice(0,4))-Number(p.birth))+' 岁',
      p.gender && p.gender!=='未指定' && p.gender,p.height && p.height+' cm',p.weight && p.weight+' kg'];
    if(values.some(Boolean)) lines.push('基础体征　'+values.filter(Boolean).map(safe).join(' · '));
  }
  return lines.length ? ['近 '+count+' 个自然日的个人记录。缺测不按零计算。',...lines].join('\n') : '';
}

export function analysisSheet(j,s,m) {
  if(m.sending) return html`<div class="ai-wait"><span class="ai-glyph">${icon('spark',28)}</span>
    <h2>正在整理分析</h2><p>GPT-6.3 Astra · 中等推理</p>
    <p class="hint">请保持页面打开。关闭可停止等待，已发送的请求可能产生费用。</p></div>`;
  const text=analysisInput(j,s.today,m.count,m.selected);
  const ready=m.keyStatus && m.keyStatus!=='未设置';
  return html`<div class="ai-heading"><span class="ai-glyph">${icon('spark',23)}</span>
    <div><b>GPT-6.3 Astra</b><small>OpenAI　·　中等推理</small></div></div>
    <div class="between"><div><b>API Key</b><p class="hint">${m.keyStatus}</p></div>
      ${action('setupKey',ready?'更换或移除':'设置密钥','soft')}</div>
    ${segments('aiPeriod',[7,14,30,90].map(n=>[n,n+' 天']),m.count)}
    <div class="group"><h3>选择要发送的内容</h3>
    <div class="chips">${Object.entries(options).map(([key,name])=>html`<button class="chip"
      data-cmd="aiToggle" data-arg="${key}" aria-pressed="${String(m.selected.includes(key))}">${name}</button>`)}</div></div>
    <div class="group"><h3>将发送的摘要</h3>
      <p class="plain summary">${text||'所选范围没有可分析的数据。可以调整选项或先导入 Apple 健康记录。'}</p></div>
    <p class="hint">只向 OpenAI 发送上方文字和分析指令，不发送完整 ZIP、图片或 PDF。请检查自填项中是否有身份信息。API 单独计费，服务方可能保留安全日志。</p>
    ${m.error && html`<p role="alert" class="issue">${m.error}</p>`}
    ${text && (ready ? action('analyze','核对并发送给 OpenAI','primary wide') : action('setupKey','设置 API Key','primary wide'))}
    ${!text && action('import','导入健康数据','soft wide')}`;
}

export function analysisReport(m,value,end,id) {
  return {id,date:end,start:shift(end,1-m.count),count:m.count,analysis:true,
    sections:[['GPT-6.3 Astra · 中等推理',[value]],['本次选项',[m.selected.map(k=>options[k]).join('、')]]]};
}
