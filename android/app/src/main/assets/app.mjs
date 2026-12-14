import { dayKey, collections, metrics, shift, loadJournal, update, mergeDays, summarize, bmi, recordFiles } from './journal.mjs';
import { renderPage, archiveRows } from './views.mjs';
import { renderSheet } from './sheets.mjs';
import { paintOrbit } from './orbit.mjs';
import { parseWearables, csvTemplate } from './wearable.mjs';
import { analysisInput, analysisReport, offlineAnalysis } from './insights.mjs';
import { inferFromFiles, parseOfflineMedicalText } from './ocr.mjs';
import { drawCode, selectApple } from './apple.mjs';

const el = selector => document.querySelector(selector);
const screen = el('#screen'), overlay = el('#overlay'), bridge = window.Journal;
const scheme = window.matchMedia('(prefers-color-scheme: dark)');
const s = {tab:'today',today:dayKey(),day:dayKey(),count:14,key:'sleepTotalMins',query:'',filter:'全部'};
const copy = value => JSON.parse(JSON.stringify(value));
const newId = () => Array.from(crypto.getRandomValues(new Uint32Array(4)),v=>v.toString(16).padStart(8,'0')).join('');
let j, modal, timer;

function notice(text) {
  const toast = el('#toast');
  toast.textContent = text;
  toast.hidden = false;
  clearTimeout(timer);
  timer = setTimeout(()=>toast.hidden=true,2800);
}

function applyTheme() {
  const dark = j.theme === '深色' || (j.theme === '跟随系统' && scheme.matches);
  document.documentElement.dataset.theme = dark ? 'dark':'light';
  bridge.dark(dark);
}

function render(top=false) {
  applyTheme();
  screen.innerHTML = renderPage(j,s);
  paintOrbit(el('#orbit'));
  if (top) window.scrollTo(0,0);
}
function sheet(position) {
  const scroll = position ?? el('.sheet-body')?.scrollTop ?? 0;
  document.body.classList.toggle('editing',Boolean(modal));
  screen.inert = Boolean(modal);
  overlay.innerHTML = modal ? renderSheet(j,s,modal) : '';
  if (modal) {
    el('.sheet-body').scrollTop = scroll;
    if (modal.qr && el('#qr')) {
      const current=modal;
      drawCode(modal.qr,el('#qr')).catch(()=>{
        if(current!==modal) return;
        bridge.stopApple();
        modal.qr=null;
        modal.error='二维码生成失败，请选择本机文件';
        sheet(0);
      });
    }
    for (const input of overlay.querySelectorAll('[data-input^="extra."]'))
      input.value = modal.extras?.[input.dataset.input] || '';
    const pasteBox = el('[data-input="ocrPaste"]');
    if (pasteBox && modal.ocrPasteText != null) pasteBox.value = modal.ocrPasteText;
  }
}
function close() {
  if (modal?.kind==='import') bridge.stopApple?.();
  if ((modal?.kind==='ai' && modal.sending) || (modal?.kind==='record' && modal.ocrRunning)) bridge.cancelAnalysis();
  for (const id of (modal?.stagedIds || [])) bridge.discard(id);
  const parent = modal?.parent;
  modal = parent;
  sheet(parent?.scroll || 0);
}
function exit() {
  if (!modal) return;
  if (modal.confirm) { modal.confirm = null; sheet(modal.scroll); }
  else if (modal.changed) {
    modal.scroll = el('.sheet-body').scrollTop;
    modal.confirm = 'discard';
    sheet(0);
  } else close();
}

function open(kind,arg='',date=s.tab==='today'?s.day:s.today) {
  const list = j[collections[kind]];
  let original, item;
  const key = kind==='metric' && metrics[arg] ? arg:'sleepTotalMins';
  if (kind==='profile') item = copy(j.profile);
  else if (kind==='check' || kind==='metric') {
    original = list[date];
    item = copy(original || {date});
  } else if (kind==='report' && !arg) {
    item = summarize(j,s.today,s.count);
    if (!item.sections.some(([,lines])=>lines.length)) return notice('这段时间没有记录可以汇总');
  } else if (list) {
    original = list.find(i=>i.id===arg);
    item = original ? copy(original) : {date};
    if (!original && kind==='med') item.active = true;
    if (!original && kind==='record') { item.labs = []; item.files = []; }
    if (original && kind==='record') {
      item.labs = item.labs || [];
      item.files = recordFiles(item);
      delete item.file;
    }
  }
  if (item && !item.id && Array.isArray(list))
    item.id = newId();
  if (modal) modal.scroll = el('.sheet-body').scrollTop;
  modal = {kind,item,key,existing:Boolean(original),limit:30,parent:modal,stagedIds:[]};
  if(kind==='ai') Object.assign(modal,{selected:['body','mood','records','labs'],count:s.count,keyStatus:bridge.keyStatus()});
  if(kind==='notices') bridge.notices();
  sheet(0);
  el('.sheet').classList.add('enter');
}
function commit(next) {
  if (!bridge.save(JSON.stringify(next))) throw Error('保存失败，请检查可用空间后重试');
  j = next;
}
function save(remove=false) {
  const {kind,item,rows} = modal;
  if (!remove && kind==='profile') {
    for (const [input,value] of Object.entries(modal.extras || {})) {
      if (!value.trim()) continue;
      const key = input.slice(6);
      item[key] = [...new Set([...(item[key] || []),value.trim()])];
    }
  }
  const next = kind==='import' ? mergeDays(j,rows,Boolean(modal.appleRows)) : update(j,kind,item,remove);
  commit(next);
  modal.stagedIds = [];
  if (!remove && s.tab==='today' && item?.date) s.day = item.date;
  if (!remove && kind==='record') { s.query=''; s.filter='全部'; }
  if (kind==='import') {
    s.key = Object.keys(metrics).find(k=>rows.some(r=>r[k]!=null)) || s.key;
    s.tab='trend';
    const periods = [7,14,30,90];
    const period = periods.find(n=>rows[0].date >= shift(s.today,1-n));
    s.count = period || 90;
    modal.parent = rows[rows.length-1].date < shift(s.today,-89) ? {kind:'history',limit:30}:null;
  }
  close();
  render(kind==='import');
  notice(remove?'已删除':rows ? `已导入 ${rows.length} 天记录` : '已保存到本机');
}

function binding(path) {
  const keys = path.split('.');
  const key = keys.pop();
  const obj = keys.reduce((obj,k)=>obj[k],modal.item);
  return {value:obj[key], set:value=>{
    if (value == null || value==='') delete obj[key];
    else obj[key] = value;
    modal.changed = true;
  }};
}
function setDate(value) {
  if (!value || value > s.today || value < '1900-01-01') throw Error('请选择今天或更早的日期');
  if (!modal) { s.day=value; render(); return; }
  if (['check','metric'].includes(modal.kind)) {
    const current = j[collections[modal.kind]][value];
    if (current && modal.changed) {
      sheet();
      throw Error('这一天已有记录，请先保存或放弃当前修改');
    }
    modal.existing = Boolean(current);
    if (current) modal.item = copy(current);
    else modal.item.date = value;
  } else binding('date').set(value);
  sheet();
}
function handleInput(node) {
  const key = node.dataset.input;
  if (!key) return;
  if (key.startsWith('extra.')) {
    modal.extras = {...modal.extras,[key]:node.value};
    modal.changed = true;
    return;
  }
  if (key==='query') { s.query=node.value; el('#results').innerHTML=archiveRows(j,s); return; }
  if (key==='ocrPaste') { modal.ocrPasteText = node.value; return; }
  if (key==='series') { s.key=node.value; render(); return; }
  if (key==='viewDate' || key==='date') { setDate(node.value); return; }
  const value = node.value.trim();
  binding(key).set(node.type==='number' && value!=='' ? Number(value):value);
  if (el('#bmi')) el('#bmi').textContent = bmi(modal.item)||'待补充';
}

function handleCommand(node) {
  const {cmd,arg,field} = node.dataset;
  const d = modal?.item;
  switch (cmd) {
    case 'date': return setDate(arg);
    case 'tab': s.tab = arg; return render(true);
    case 'period': s.selected=null; s.count = Number(arg); return render();
    case 'filter': s.filter = arg; return render();
    case 'clear': s.filter='全部'; s.query=''; return render();
    case 'theme': commit({...j,theme:arg}); return render();
    case 'day': return open('metric',s.key,arg);
    case 'pastCheck': return open('check','',arg);
    case 'close': return exit();
    case 'save': return save();
    case 'resume': return exit();
    case 'setupKey': return bridge.setupKey();
    case 'aiPeriod': modal.count=Number(arg); modal.error=null; break;
    case 'aiToggle': {
      const values=new Set(modal.selected);
      if(values.has(arg)) values.delete(arg); else values.add(arg);
      modal.selected=[...values]; modal.error=null; break;
    }
    case 'analyze': {
      if(modal.kind!=='ai' || modal.sending) return;
      const text=analysisInput(j,s.today,modal.count,modal.selected);
      if(!text) return notice('请选择有数据的项目');
      if(text!==el('.summary').textContent) { sheet(0); return notice('内容有更新，请重新核对'); }
      modal.sending=true; modal.error=null;
      sheet(0); return bridge.analyze(text);
    }
    case 'offlineAnalyze': {
      if(modal.kind!=='ai' || modal.sending) return;
      const text=analysisInput(j,s.today,modal.count,modal.selected);
      if(!text) return notice('请选择有数据的项目');
      const reportText=offlineAnalysis(j,s.today,modal.count,modal.selected);
      modal={kind:'report',item:analysisReport(modal,reportText,s.today,newId(),true),parent:modal.parent};
      return sheet(0);
    }
    case 'scan':
    case 'appleFile': {
      bridge.stopApple();
      Object.assign(modal,{qr:null,waiting:cmd==='scan',error:null,progress:null});
      sheet(0);
      return cmd==='scan' ? bridge.receiveApple() : bridge.chooseApple();
    }
    case 'applePeriod': selectApple(modal,s,Number(arg));modal.limit=30;return sheet(0);
    case 'delete': modal.scroll=el('.sheet-body').scrollTop; modal.confirm='delete'; return sheet(0);
    case 'confirm': return modal.confirm==='delete' ? save(true) : close();
    case 'active': binding('active').set(arg==='true'); break;
    case 'more': modal.limit+=30; break;
    case 'select': {
      const b = binding(field);
      const value = field in metrics || ['height','weight','severity'].includes(field) ? Number(arg):arg;
      b.set(b.value===value ? null:value);
      break;
    }
    case 'toggle': {
      const b = binding(field);
      const set = new Set(b.value);
      if (set.has(arg)) set.delete(arg);
      else set.add(arg);
      b.set([...set]);
      break;
    }
    case 'extra': {
      const input = el(`[data-input="extra.${arg}"]`);
      if (!input.value.trim()) return input.focus();
      if (modal.extras) delete modal.extras[input.dataset.input];
      binding(arg).set([...new Set([...(d[arg]||[]),input.value.trim()])]);
      break;
    }
    case 'step': {
      const b = binding(field);
      if (b.value==null) return notice('先选一个接近的数值，再微调');
      b.set(Math.max(+node.dataset.min,Math.min(+node.dataset.max, Math.round((b.value+Number(arg))*100)/100)));
      break;
    }
    case 'unset': binding(arg).set(null); break;
    case 'lab': modal.lab=Number(arg); break;
    case 'metricKey': modal.key=arg; break;
    case 'addLab':
      d.labs.push({flag:'未标注'}); modal.changed=true; sheet();
      return Array.from(document.querySelectorAll('.lab')).pop().scrollIntoView({block:'start'});
    case 'removeLab': d.labs.splice(+arg,1); modal.changed=true; break;
    case 'choose': return bridge.choose(modal.kind==='import');
    case 'template': return bridge.exportTemplate(csvTemplate);
    case 'preview': {
      const files = recordFiles(d);
      const target = files[Number(arg) || 0];
      if (target) return bridge.preview(target.id, target.type==='PDF');
      return;
    }
    case 'fileLabel': {
      const idx = Number(arg.split(':')[0]);
      const label = arg.slice(arg.indexOf(':') + 1);
      const files = recordFiles(d);
      if (files[idx]) {
        files[idx].label = files[idx].label === label ? '' : label;
        d.files = files;
        delete d.file;
        modal.changed = true;
      }
      break;
    }
    case 'removeFile': {
      const idx = Number(arg) || 0;
      const files = recordFiles(d);
      const removed = files.splice(idx, 1)[0];
      if (removed && modal.stagedIds?.includes(removed.id)) {
        bridge.discard(removed.id);
        modal.stagedIds = modal.stagedIds.filter(id => id !== removed.id);
      }
      d.files = files;
      delete d.file;
      modal.changed = true;
      break;
    }
    case 'ocrRecord': {
      if (modal.kind!=='record' || modal.ocrRunning) return;
      const files = recordFiles(d);
      if (!files.length) return notice('请先添加图片或 PDF 原件');
      modal.ocrError = null;
      modal.ocrNotice = null;
      return bridge.extractRecord(JSON.stringify(files), s.today);
    }
    case 'cancelOcr': {
      if (modal.kind==='record' && modal.ocrRunning) {
        bridge.cancelAnalysis();
        modal.ocrRunning = false;
      }
      break;
    }
    case 'toggleOfflineOcr': {
      modal.showOfflineOcr = !modal.showOfflineOcr;
      if (!modal.showOfflineOcr && modal.ocrError) modal.ocrError = null;
      break;
    }
    case 'offlineOcr': {
      if (modal.kind!=='record') return;
      const raw = (modal.ocrPasteText || '').trim();
      if (!raw) return notice('请先在上方粘贴病历或检查单文字');
      const parsed = parseOfflineMedicalText(raw, s.today);
      applyOcrPayload(parsed, '本机离线解析');
      modal.ocrError = null;
      break;
    }
    default: return open(cmd,arg);
  }
  sheet();
}

function applyOcrPayload(res, sourceLabel) {
  const d = modal.item;
  const filled = [];
  if (res.date && res.date <= s.today) { d.date = res.date; filled.push('日期'); }
  if (res.kind) { d.kind = res.kind; }
  if (res.hospital) { d.hospital = res.hospital; filled.push('医院'); }
  if (res.department) { d.department = res.department; }
  if (res.diagnosis) { d.diagnosis = res.diagnosis; filled.push('诊断'); }
  const medLine = Array.isArray(res.meds) && res.meds.length
    ? '处方用药：' + res.meds.map(m => [m.name, m.dose, m.frequency].filter(Boolean).join(' ')).join('；')
    : '';
  const mergedNotes = [res.notes, medLine].filter(Boolean).join(' ');
  if (mergedNotes) { d.notes = mergedNotes.slice(0, 320); filled.push('摘要'); }
  if (Array.isArray(res.labs) && res.labs.length) {
    const existingKeys = new Set((d.labs || []).map(l => `${l.name}|${l.value}`));
    let added = 0;
    for (const l of res.labs) {
      const k = `${l.name}|${l.value}`;
      if (!existingKeys.has(k)) {
        d.labs.push(l);
        existingKeys.add(k);
        added++;
      }
    }
    if (added) filled.push(`${added} 项指标`);
  }
  modal.changed = true;
  const warn = res.partialWarning ? `（${res.partialWarning}）` : '';
  modal.ocrNotice = filled.length
    ? `${sourceLabel}已填充：${filled.join('、')}${warn}。请核对原件后点击底部“保存”。`
    : `${sourceLabel}完成但未检测到可填充字段${warn}，请手动补充。`;
}

window.receiveFile = (kind,value) => {
  if(kind==='notices') {
    if(modal?.kind!=='notices') return;
    modal.notices=value;
  } else if(kind==='keyState') {
    if(modal?.kind==='ai') { modal.keyStatus=value; modal.error=null; }
    else if(modal?.kind==='record') { modal.ocrError=null; notice('API Key 已更新：'+value); }
  } else if(kind.startsWith('ai')) {
    if(modal?.kind!=='ai') return;
    if(!modal.sending) return;
    else {
      modal.sending=false;
      if(kind==='aiError') modal.error=value;
      if(kind==='aiAnswer') {
        modal={kind:'report',item:analysisReport(modal,value,s.today,newId()),parent:modal.parent};
      }
    }
  } else if(kind.startsWith('apple')) {
    if(modal?.kind!=='import') return;
    if(kind==='appleUrl') modal.qr=value;
    if(kind==='appleProgress') {modal.progress=Number(value);modal.qr=null;}
    if(kind==='appleError') {modal.error=value;modal.qr=null;modal.progress=null;}
    if(kind==='appleRows') {
      try {
        const rows=JSON.parse(value);
        mergeDays(j,rows,true);
        modal.appleRows=rows;modal.qr=null;modal.progress=null;modal.waiting=false;
        selectApple(modal,s,0);
      } catch(e) {
        modal.error='数据校验失败。没有更改原有记录。';
      }
    }
  } else if (kind==='table') {
    if (modal?.kind!=='import') return;
    try {
      const rows = parseWearables(value);
      mergeDays(j,rows);
      modal.rows = rows;
    } catch (e) { return notice(e.message); }
  } else if (kind.startsWith('ocr')) {
    if (modal?.kind!=='record') return;
    if (kind==='ocrStart') { modal.ocrRunning = true; modal.ocrProgress = value || '正在识别单据…'; modal.ocrError = null; modal.ocrNotice = null; }
    else if (kind==='ocrProgress') { modal.ocrRunning = true; modal.ocrProgress = value; }
    else if (kind==='ocrCancel') { modal.ocrRunning = false; modal.ocrProgress = null; }
    else if (kind==='ocrError') {
      modal.ocrRunning = false;
      modal.ocrProgress = null;
      modal.ocrError = value;
      modal.showOfflineOcr = true;
      const inferred = inferFromFiles(recordFiles(modal.item), s.today);
      const prefilled = [];
      if (inferred.date && modal.item.date === s.today) { modal.item.date = inferred.date; prefilled.push('日期'); }
      if (inferred.kind && !modal.item.kind) { modal.item.kind = inferred.kind; prefilled.push('类型'); }
      if (prefilled.length) {
        modal.changed = true;
        modal.ocrNotice = `已根据文件名自动预填：${prefilled.join('、')}。你可点击“接口与密钥”切换国内直连预设，或直接使用下方“离线文本解析”兜底。`;
      }
    }
    else if (kind==='ocrResult') {
      modal.ocrRunning = false;
      modal.ocrProgress = null;
      try {
        const res = JSON.parse(value);
        applyOcrPayload(res, 'AI 自动识别');
      } catch {
        modal.ocrError = 'OCR 结果解析失败，请使用下方“离线文本解析”兜底或重试';
        modal.showOfflineOcr = true;
      }
    }
  } else if (kind==='files') {
    let added = [];
    try { added = JSON.parse(value); } catch { return; }
    if (modal?.kind!=='record') {
      for (const f of added) if (f?.id) bridge.discard(f.id);
      return;
    }
    const existing = recordFiles(modal.item);
    for (const f of added) {
      if (!f?.id) continue;
      if (existing.length >= 8) { bridge.discard(f.id); continue; }
      existing.push({id:f.id, type:f.type || '图片', name:f.name || '', label:modal.item.kind || ''});
      modal.stagedIds.push(f.id);
    }
    modal.item.files = existing;
    delete modal.item.file;
    modal.changed = true;
  } else {
    if (modal?.kind!=='record') return bridge.discard(value);
    const existing = recordFiles(modal.item);
    existing.push({id:value, type:kind, label:modal.item.kind || ''});
    modal.item.files = existing;
    delete modal.item.file;
    modal.stagedIds.push(value);
    modal.changed = true;
  }
  sheet(kind === 'ocrProgress' ? undefined : 0);
};
window.goBack = () => {
  if (modal) exit();
  else if (s.tab!=='today') { s.tab='today'; render(true); }
  else if (s.day!==s.today) setDate(s.today);
  else return false;
  return true;
};

function start() {
  j = loadJournal(bridge.load());
  render();
  scheme.addListener(applyTheme);
  document.addEventListener('visibilitychange',()=>{
    const now=dayKey();
    if (!document.hidden && s.today!==now) {
      if (s.day===s.today) s.day=now;
      s.today=now;
      render();
    }
  });
  document.addEventListener('click',event=>{
    const chart = event.target.closest('[data-plot="days"]');
    if (chart) {
      const rect = chart.getBoundingClientRect();
      const fraction = ((event.clientX-rect.left)/rect.width*320-6)/308;
      const index = Math.round(Math.min(1,Math.max(0,fraction))*(s.count-1));
      s.selected = shift(s.today,index+1-s.count);
      render();
      return;
    }
    const node = event.target.closest('[data-cmd]');
    if (!node) return;
    try { handleCommand(node); } catch(e) { notice(e.message); }
  });
  document.addEventListener('input',event=>{
    try { handleInput(event.target); } catch(e) { notice(e.message); }
  });
  document.addEventListener('keydown',event=>{ if (event.key==='Escape') window.goBack(); });
}
try { start(); } catch {
  screen.innerHTML = '<p class="start">无法打开本机档案。请关闭后重新打开，勿清除应用数据或卸载。</p>';
}
