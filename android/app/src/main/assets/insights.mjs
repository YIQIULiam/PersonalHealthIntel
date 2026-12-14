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
    const rank=f=>f==='危急'?0:['偏高','偏低','异常'].includes(f)?1:2;
    const labs=j.records.filter(within).flatMap(r=>(r.labs||[]).map(l=>[ago(r),l]))
      .sort(([,a],[,b])=>rank(a.flag)-rank(b.flag));
    if(labs.length>40) lines.push('检验值优先列异常项与最近共 40 项（总计 '+labs.length+' 项）。');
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

export function offlineAnalysis(j,end,count,selected) {
  const dates=range(end,count);
  const within=item=>item.date>=dates[0] && item.date<=end;
  const paragraphs=[];

  const symptoms=selected.includes('symptoms') ? j.symptoms.filter(within) : [];
  const visits=selected.includes('records') ? j.records.filter(within) : [];
  const labs=selected.includes('labs') ? j.records.filter(within).flatMap(r=>(r.labs||[]).map(l=>({date:r.date,...l}))) : [];
  const meds=selected.includes('meds') ? j.meds.filter(r=>r.active && r.date<=end) : [];

  // Red-flag check
  const urgentSymptoms=symptoms.filter(s=>Number(s.severity)>=8 || /胸痛|呼吸困难|晕厥|意识|咯血|剧烈头痛|抽搐|高热/.test(s.name||''));
  const criticalLabs=labs.filter(l=>l.flag==='危急');
  const abnormalLabs=labs.filter(l=>['偏高','偏低','异常','危急'].includes(l.flag));

  // Paragraph 1: Overview & wearables/mood trends
  const p1=[];
  if(urgentSymptoms.length || criticalLabs.length) {
    const reasons=[
      ...urgentSymptoms.map(s=>`${s.name}（${s.severity}/10）`),
      ...criticalLabs.map(l=>`${l.name} ${l.value}${l.unit||''}（危急）`)
    ].slice(0,4);
    p1.push(`【就医优先提示】近期记录包含高风险条目：${reasons.join('、')}，建议尽快线下就医或联系医生评估，切勿仅凭本报告延误诊治。`);
  }
  const bodyLines=[];
  if(selected.includes('body')) {
    for(const [key,[name]] of Object.entries(metrics)) {
      const series=dates.map(day=>({value:j.days[day]?.[key]}));
      const valid=series.filter(p=>Number.isFinite(p.value));
      if(!valid.length) continue;
      const half=Math.floor(count/2);
      const first=series.slice(0,half).filter(p=>Number.isFinite(p.value));
      const second=series.slice(half).filter(p=>Number.isFinite(p.value));
      let delta='';
      if(first.length && second.length) {
        const diff=average(second)-average(first);
        if(Math.abs(diff)>0.01) delta=diff>0?'（后半段上升）':'（后半段下降）';
      }
      bodyLines.push(`${name}均值 ${display(key,average(valid))}${delta}`);
    }
  }
  if(bodyLines.length) p1.push(`近 ${count} 天体征概览：${bodyLines.join('；')}。`);
  if(selected.includes('mood')) {
    const groups=moods.map(m=>[m,dates.filter(date=>j.checkins[date]?.mood===m).length]).filter(([,n])=>n);
    if(groups.length) p1.push(`主观感受分布：${groups.map(([m,n])=>`${m} ${n} 天`).join('、')}。`);
  }
  if(selected.includes('profile') && j.profile) {
    const p=j.profile;
    const bits=[p.birth && `约 ${Number(end.slice(0,4))-Number(p.birth)} 岁`,p.gender && p.gender!=='未指定' && p.gender,
      p.height && `${p.height} cm`,p.weight && `${p.weight} kg`].filter(Boolean);
    if(bits.length) p1.push(`基础档案：${bits.join(' · ')}。`);
  }
  paragraphs.push(p1.length ? p1.join('') : `近 ${count} 天体征与感受数据较少，建议补充近期穿戴数据或每日打卡以提高分析准确度。`);

  // Paragraph 2: Medical records, abnormal labs, symptoms & meds
  const p2=[];
  if(visits.length) {
    const diagList=visits.filter(r=>r.diagnosis).slice(0,5).map(r=>`${r.date} ${r.kind||'就诊'}（${r.diagnosis}）`);
    p2.push(`近 ${count} 天共有 ${visits.length} 次就诊档案`+(diagList.length?`，主要结论：${diagList.join('；')}。`:'。'));
  }
  if(abnormalLabs.length) {
    const topAbn=abnormalLabs.slice(0,8).map(l=>`${l.name} ${l.value}${l.unit||''}（${l.flag}${l.ref?'，参考 '+l.ref:''}）`);
    p2.push(`需重点关注的异常检验指标（共 ${abnormalLabs.length} 项）：${topAbn.join('；')}。`);
  } else if(labs.length) {
    p2.push(`已录入的 ${labs.length} 项检验指标暂未标注偏高/偏低/异常标记，仍请对照原单参考区间复核。`);
  }
  if(symptoms.length) {
    const topSym=symptoms.slice(0,5).map(s=>`${s.name}${s.severity?'('+s.severity+'/10)':''}`);
    p2.push(`近期不适记录 ${symptoms.length} 条：${topSym.join('、')}。`);
  }
  if(meds.length) {
    p2.push(`当前在用药物/补剂 ${meds.length} 项：${meds.slice(0,6).map(m=>[m.name,m.dose].filter(Boolean).join(' ')).join('、')}。`);
  }
  paragraphs.push(p2.length ? p2.join('') : '所选时间范围内暂无异常检验指标、症状或就诊结论记录。');

  // Paragraph 3: Actionable lifestyle & follow-up recommendations
  const p3=[];
  const sleepPts=dates.map(d=>({value:j.days[d]?.sleepTotalMins})).filter(p=>Number.isFinite(p.value));
  if(sleepPts.length && average(sleepPts)<420) p3.push('近期平均睡眠不足 7 小时，建议固定入睡时间并减少睡前屏幕暴露。');
  const stepsPts=dates.map(d=>({value:j.days[d]?.steps})).filter(p=>Number.isFinite(p.value));
  if(stepsPts.length && average(stepsPts)<5000) p3.push('日均步数偏低，若无医嘱限制可循序渐进增加日常步行或轻中度有氧活动。');
  const spo2Pts=dates.map(d=>({value:j.days[d]?.spo2})).filter(p=>Number.isFinite(p.value));
  if(spo2Pts.length && Math.min(...spo2Pts.map(p=>p.value))<95) p3.push('记录中出现低于 95% 的血氧读数，如伴胸闷气短请及时复测并就医。');
  if(abnormalLabs.length) p3.push('针对异常检验指标，建议在医生指导下结合饮食控制、规律作息，并按医嘱周期复查对比趋势。');
  if(j.profile?.allergies?.length) p3.push(`用药与饮食注意避开已记录过敏原：${j.profile.allergies.join('、')}。`);
  if(!p3.length) p3.push('建议保持规律作息、均衡饮食与适度运动，并持续记录体征与检验单以便追踪长期变化。');
  paragraphs.push('个性化建议：'+p3.join(''));

  // Paragraph 4: Doctor consultation checklist
  const questions=[];
  if(abnormalLabs.length) questions.push(`1. 近期 ${abnormalLabs.slice(0,3).map(l=>l.name).join('、')} 出现异常，是否需要复查或进一步排查原因？`);
  if(visits.some(r=>r.diagnosis)) questions.push(`2. 结合“${visits.find(r=>r.diagnosis).diagnosis}”的诊断，目前恢复情况如何、多久需要复诊？`);
  if(meds.length) questions.push(`3. 目前在用的 ${meds.slice(0,3).map(m=>m.name).join('、')} 剂量与疗程是否需要调整，有无相互作用？`);
  if(symptoms.length) questions.push(`${questions.length+1}. 近期出现的 ${symptoms[0].name} 与现有检验指标或用药是否有关联？`);
  if(questions.length<3) questions.push(`${questions.length+1}. 结合我的年龄和基础体征，下一次全面体检建议重点加查哪些项目？`);
  paragraphs.push('下次就医沟通清单（本机离线引擎生成，非医疗诊断，仅供参考）：\n'+questions.join('\n'));

  return paragraphs.join('\n\n');
}

export function analysisSheet(j,s,m) {
  if(m.sending) return html`<div class="ai-wait"><span class="ai-glyph">${icon('spark',28)}</span>
    <h2>正在整理分析</h2><p>${m.keyStatus && m.keyStatus!=='未设置' ? m.keyStatus : 'AI 综合分析'}</p>
    <p class="hint">请保持页面打开。关闭可停止等待，已发送的请求可能产生费用。</p></div>`;
  const text=analysisInput(j,s.today,m.count,m.selected);
  const ready=m.keyStatus && m.keyStatus!=='未设置';
  return html`<div class="ai-heading"><span class="ai-glyph">${icon('spark',23)}</span>
    <div><b>AI 综合健康分析</b><small>支持国内直连预设 · 自动协议兜底 + 本机离线兜底</small></div></div>
    <div class="between"><div><b>API 接口与密钥</b><p class="hint">${m.keyStatus}</p></div>
      ${action('setupKey',ready?'更换接口或密钥':'配置接口与密钥','soft')}</div>
    ${segments('aiPeriod',[[7,'7 天'],[30,'30 天'],[90,'90 天'],[365,'近 1 年']],m.count)}
    <div class="group"><h3>选择要发送的内容</h3>
    <div class="chips">${Object.entries(options).map(([key,name])=>html`<button class="chip"
      data-cmd="aiToggle" data-arg="${key}" aria-pressed="${String(m.selected.includes(key))}">${name}</button>`)}</div></div>
    <div class="group"><h3>将分析的摘要</h3>
      <p class="plain summary">${text||'所选范围没有可分析的数据。可以调整选项或先导入健康数据/病历。'}</p></div>
    <p class="hint">云端分析只向你配置的接口发送上方文字摘要，不发送完整 ZIP、图片或 PDF。如网络受限或接口报错，可随时使用下方“本机离线综合分析（兜底）”，零网络、零费用、100% 本地完成。</p>
    ${m.error && html`<p role="alert" class="issue">${m.error}</p>`}
    ${text && (ready ? action('analyze','核对并发送给 AI 分析',m.error?'soft wide':'primary wide') : action('setupKey','配置 API 接口与密钥','soft wide'))}
    ${text && action('offlineAnalyze','本机离线综合分析（兜底）',(!ready || m.error)?'primary wide':'soft wide')}
    ${!text && action('import','导入健康数据','soft wide')}`;
}

export function analysisReport(m,value,end,id,isOffline=false) {
  const heading=isOffline ? '本机离线综合分析（兜底）' : (m.keyStatus && m.keyStatus!=='未设置' ? `AI 综合分析 · ${m.keyStatus}` : 'AI 综合分析');
  return {id,date:end,start:shift(end,1-m.count),count:m.count,analysis:true,offline:Boolean(isOffline),
    sections:[[heading,[value]],['本次选项',[m.selected.map(k=>options[k]).join('、')]]]};
}
