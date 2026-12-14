// Dates in this app represent a calendar day on the device, independent of UTC.
const pad = n => String(n).padStart(2, '0');
export const dayKey = (d = new Date()) => `${d.getFullYear()}-${pad(d.getMonth()+1)}-${pad(d.getDate())}`;
export function shift(day, n) {
  const d = new Date(day + 'T12:00:00');
  d.setDate(d.getDate() + n);
  return dayKey(d);
}
export const range = (end, count) => Array.from({length: count}, (_, i) => shift(end, i-count+1));
export const weekDay = day => '日一二三四五六'[new Date(day + 'T12:00:00').getDay()];
export const pretty = day => `${+day.slice(5,7)}月${+day.slice(-2)}日`;
export const byDate = (a,b) => b.date.localeCompare(a.date);
export const moods = ['很疲惫','有点累','还不错','很舒适','活力满满'];
export const kinds = ['检验单','体检报告','门诊病历','影像检查','处方','其他'];
export const flags = ['未标注','正常','偏高','偏低','异常','危急'];
export const recordFiles = r => Array.isArray(r?.files) && r.files.length ? r.files : (r?.file ? [r.file] : []);
export const flagged = r => (r.labs || []).some(lab => flags.indexOf(lab.flag) >= 2);
export const typeLabels = {check:'每日状态',symptom:'症状',med:'用药与补剂',record:'病历',metric:'身体数据',profile:'个人档案',report:'就诊摘要'};
export const collections = {check:'checkins',symptom:'symptoms',med:'meds',record:'records',metric:'days',report:'reports'};
export const metrics = {
  sleepTotalMins: ['睡眠','分钟','moon',0,1440,30,[360,390,420,450,480,510,540]],
  steps: ['步数','步','walk',0,200000,500,[2000,4000,6000,8000,10000,12000]],
  restingHeartRate: ['静息心率','bpm','heart',1,300,1,[50,55,60,65,70,75,80,85,90]],
  hrvMs: ['心率变异性','ms','pulse',0,1000,1,[20,30,40,50,60,70,80,90]],
  spo2Avg: ['平均血氧','%','drop',0,100,0.1,[94,95,96,97,98,99,100]],
  exerciseMins: ['运动','分钟','walk',0,1440,5,[10,15,20,30,45,60,90]],
  activeCalories: ['活动热量','kcal','fire',0,20000,10,[100,200,300,400,500,600]],
  deepSleepMins: ['深睡','分钟','moon',0,1440,5,[30,45,60,75,90,105,120]],
  lightSleepMins: ['浅睡','分钟','moon',0,1440,5,[120,150,180,210,240,270]],
  remSleepMins: ['快速眼动','分钟','moon',0,1440,5,[30,45,60,75,90,105,120]]
};
export function display(key, value) {
  if (value == null) return '未记录';
  if (key === 'sleepTotalMins') {
    const mins = Math.round(value);
    return `${Math.floor(mins/60)} 小时${mins%60 ? ' '+mins%60+' 分' : ''}`;
  }
  return `${Number(value.toFixed(1)).toLocaleString('zh-CN')} ${metrics[key][1]}`;
}
export function bmi(profile) {
  return profile.height && profile.weight ? (profile.weight * 10000 / profile.height ** 2).toFixed(1) : '';
}
export function emptyJournal() {
  return {version:1, theme:'跟随系统', profile:{}, days:{}, checkins:{}, symptoms:[], meds:[], records:[], reports:[]};
}
export function loadJournal(text) {
  if (text === '') return emptyJournal();
  const j = JSON.parse(text);
  if (!j || j.version !== 1 || !j.profile || !j.days || !j.checkins ||
    ![j.records,j.symptoms,j.meds,j.reports].every(Array.isArray)) throw Error('无法读取本机档案');
  return j;
}
export function hasEntry(j, date) {
  return Boolean(j.checkins[date] || j.days[date] ||
    [j.records,j.symptoms,j.meds].some(list => list.some(row => row.date === date)));
}
export function recentSeries(j, key, end, count) {
  return range(end,count).map(date => ({ date, value: j.days[date]?.[key] }));
}
export function average(series) {
  const values = series.map(m => m.value).filter(Number.isFinite);
  return values.length ? values.reduce((a,b) => a+b,0)/values.length : null;
}
export function validate(item, kind, today = dayKey()) {
  if (kind !== 'profile' && (!item.date || item.date > today || !/^\d{4}-\d\d-\d\d$/.test(item.date)
      || shift(item.date,0) !== item.date)) throw Error('请选择有效日期，最晚可选今天');
  if (kind === 'check' && !item.mood) throw Error('请选择当天的感受');
  if (kind === 'symptom') {
    if (!item.name) throw Error('请选择或填写一种症状');
    if (!item.severity) throw Error('请选择不适程度');
  }
  if (kind === 'med' && !item.name) throw Error('请按包装填写名称，或选择历史用药');
  if (kind === 'record') {
    if (!item.kind) throw Error('请选择单据类型');
    if (!recordFiles(item).length && !item.notes && !item.diagnosis && !item.labs.length)
      throw Error('请添加原件、诊断、指标或摘要');
    if (item.labs.some(l => !l.name || !l.value)) throw Error('请补全指标名称和结果，或移除空行');
  }
  if (kind === 'metric') {
    if (!Object.keys(metrics).some(k => item[k] != null)) throw Error('请至少记录一项数据');
    for (const [key,[label,,,min,max]] of Object.entries(metrics)) {
      const n = item[key];
      if (n == null) continue;
      if (!Number.isFinite(n) || n < min || n > max) throw Error(`请核对${label}，支持 ${min} 至 ${max}`);
      if ((key.endsWith('Mins') || key === 'steps') && !Number.isInteger(n)) throw Error(`${label}请填整数`);
    }
    const stages = (item.deepSleepMins || 0) + (item.lightSleepMins || 0) + (item.remSleepMins || 0);
    if (stages > (item.sleepTotalMins ?? 1440)) throw Error(`${pretty(item.date)} 的睡眠分期之和超过总时长`);
  }
  if (kind === 'profile') {
    for (const [key,label,min,max] of [['height','身高',30,270],['weight','体重',1,500]]) {
      if (item[key] != null && !(item[key] >= min && item[key] <= max)) throw Error(`请核对${label}，支持 ${min} 至 ${max}`);
    }
  }
}
export function update(j, kind, item, remove = false) {
  if (!remove) validate(item,kind);
  if (kind === 'profile') return {...j,profile:item};
  const field = collections[kind];
  if (kind === 'check' || kind === 'metric') {
    const map = {...j[field]};
    if (remove) delete map[item.date];
    else map[item.date] = item;
    return {...j,[field]:map};
  }
  const list = j[field].filter(old => old.id !== item.id);
  if (!remove) list.unshift(item);
  return {...j,[field]:list.sort(byDate)};
}
export function mergeDays(j, rows, replaceSleep=false) {
  const days = {...j.days};
  for (const row of rows) {
    const base = {...days[row.date]};
    if (replaceSleep && row.sleepTotalMins!=null) {
      for (const key of ['deepSleepMins','lightSleepMins','remSleepMins']) delete base[key];
    }
    const merged = {...base, ...row};
    validate(merged,'metric');
    days[row.date] = merged;
  }
  return {...j,days};
}

// Snapshot the selected period, without diagnoses, invented baselines or guesses about missing days.
export function summarize(j, end, count) {
  const dates = range(end,count);
  const within = item => item.date >= dates[0] && item.date <= end;
  const records = j.records.filter(within);
  const complaints = j.symptoms.filter(within);
  const active = j.meds.filter(m => m.active && m.date <= end);
  const observations = Object.keys(metrics).flatMap(key => {
    const series = recentSeries(j,key,end,count).filter(p => p.value != null);
    if (!series.length) return [];
    return [`${metrics[key][0]}平均 ${display(key, average(series))}（${series.length} 天）`];
  });
  const moodCounts = moods.map(m => [m,dates.filter(d => j.checkins[d]?.mood === m).length])
    .filter(([,n]) => n).map(([m,n]) => `${m} ${n} 天`);
  return {
    date:end, start:dates[0], count,
    sections:[
      ['日常感受',moodCounts],
      ['身体数据',observations],
      ['症状记录',complaints.map(s => `${pretty(s.date)} · ${s.name}  ${s.severity}/10 ${s.duration || ''}`)],
      ['病历与标记',records.map(r => {
        const labs = (r.labs || []).filter(l => flags.indexOf(l.flag) >= 2)
          .map(l => `${l.name} ${l.value} ${l.unit || ''}（${l.flag}）`);
        return [pretty(r.date),r.kind,r.diagnosis,...labs].filter(Boolean).join(' · ');
      })],
      ['当前在用',active.map(m => [m.name,m.dose,m.frequency].filter(Boolean).join(' · '))],
      ['登记的过敏原',j.profile.allergies || []]
    ]
  };
}

// Only compare plain numeric lab results with the same recorded name and unit.
// '<5', qualitative results and results without a unit stay visible on the original.
export function labHistory(records) {
  const groups = new Map();
  for (const r of records) {
    for (const lab of r.labs) {
      if (!lab.unit || !/^[+-]?(?:\d+\.?\d*|\.\d+)$/.test(lab.value)) continue;
      const value = Number(lab.value);
      if (!Number.isFinite(value)) continue;
      const id = JSON.stringify([lab.name,lab.unit]);
      if (!groups.has(id)) groups.set(id,{name:lab.name,unit:lab.unit,points:[]});
      groups.get(id).points.push({date:r.date,id:r.id,value,text:lab.value,flag:lab.flag});
    }
  }
  return [...groups.values()].filter(group=>group.points.length>1).map(group=>{
    group.points.sort(byDate).reverse();
    return group;
  });
}
