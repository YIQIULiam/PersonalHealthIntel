import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyJournal,mergeDays} from '../app/src/main/assets/journal.mjs';
import {analysisInput,analysisReport,offlineAnalysis} from '../app/src/main/assets/insights.mjs';
import {selectApple} from '../app/src/main/assets/apple.mjs';

const end='2025-02-02';
test('only selected fields enter a relative, missing-aware summary',()=>{
  const j=emptyJournal();
  j.profile={name:'私密昵称',birth:2000,history:['私密病史']};
  j.days[end]={date:end,steps:5000};
  j.days['2023-01-02']={date:'2023-01-02',steps:7200};
  j.checkins[end]={date:end,mood:'还不错',notes:'私密备注'};
  j.records=[{date:end,notes:'私密病历',file:{id:'私密文件'},labs:[{name:'示例',value:'4',unit:'mmol/L'}]}];
  j.symptoms=[{date:end,name:'头痛',severity:1,notes:'私密备注'}];
  j.meds=[{date:end,name:'测试剂',active:true,dose:'user@example.invalid'}];
  const basic=analysisInput(j,end,7,['body','mood']);
  assert.match(basic,/5,?000 步（1 天）/);
  assert.match(basic,/还不错 1 天/);
  assert.match(basic,/前 3 天 缺测/);
  assert.doesNotMatch(basic,/私密|2025|头痛|测试剂|示例|7,?200|25 岁/);
  const extra=analysisInput(j,end,7,['profile','meds','symptoms','labs']);
  for(const s of ['约 25 岁','头痛','示例','测试剂','已隐藏']) assert.ok(extra.includes(s));
  assert.doesNotMatch(extra,/私密|2025|还不错|example|步数/);
  assert.equal(analysisInput(j,end,7,[]),'');
  assert.equal(analysisInput(emptyJournal(),end,7,['body','mood']),'');
  const r=analysisReport({count:7,selected:['body']},'观察',end,'test');
  assert.equal(r.start,'2025-01-27');
  assert.ok(r.analysis);
});

test('Apple reimports replace same-night stages, preserve unrelated data and respect range',()=>{
  const j=emptyJournal();
  j.days[end]={date:end,sleepTotalMins:410,deepSleepMins:140,steps:700};
  const m={appleRows:[{date:'2024-01-01',steps:2},{date:end,sleepTotalMins:90,remSleepMins:40}]};
  selectApple(m,{today:end},30);
  assert.equal(m.rows.length,1);
  const merged=mergeDays(j,m.rows,true);
  assert.deepEqual(merged.days[end],{date:end,sleepTotalMins:90,remSleepMins:40,steps:700});
  assert.equal(j.days[end].deepSleepMins,140);
  assert.deepEqual(mergeDays(merged,m.rows,true),merged);
  selectApple(m,{today:end},0);
  assert.equal(m.rows.length,2);
});

test('selected records include multi-file visit diagnosis, prescription notes and lab refs with PII stripped',()=>{
  const j=emptyJournal();
  j.records=[{
    id:'v1',date:end,kind:'门诊病历',department:'内分泌科',
    diagnosis:'高尿酸血症倾向',
    notes:'处方用药：别嘌醇 100mg 每日一次；联系 13800138000',
    files:[
      {id:'1',type:'图片',label:'门诊病历'},
      {id:'2',type:'PDF',label:'检验单'},
      {id:'3',type:'图片',label:'处方'}
    ],
    labs:[{name:'尿酸',value:'486',unit:'μmol/L',ref:'208-428',flag:'偏高'}]
  }];
  const out=analysisInput(j,end,7,['records','labs']);
  assert.match(out,/含 3 份单据\(门诊病历\/检验单\/处方\)/);
  assert.match(out,/诊断：高尿酸血症倾向/);
  assert.match(out,/处方用药：别嘌醇/);
  assert.match(out,/参考 208-428/);
  assert.match(out,/\[已隐藏\]/);
  assert.doesNotMatch(out,/13800138000/);
});

test('offlineAnalysis generates red-flag warning, trend summary and doctor questions without network',()=>{
  const j=emptyJournal();
  j.profile={birth:1992,gender:'男',height:175,weight:72,allergies:['青霉素']};
  j.days[end]={date:end,sleepTotalMins:360,steps:3200,spo2:94};
  j.symptoms=[{date:end,name:'胸痛',severity:8}];
  j.meds=[{date:end,name:'阿托伐他汀',dose:'20mg',active:true}];
  j.records=[{
    id:'r1',date:end,kind:'体检报告',diagnosis:'高尿酸血症',
    labs:[{name:'尿酸',value:'512',unit:'μmol/L',ref:'208-428',flag:'偏高'}]
  }];
  const report=offlineAnalysis(j,end,14,['body','symptoms','records','labs','meds','profile']);
  assert.match(report,/就医优先提示/);
  assert.match(report,/胸痛/);
  assert.match(report,/尿酸 512/);
  assert.match(report,/青霉素/);
  assert.match(report,/下次就医沟通清单/);
  const wrapped=analysisReport({count:14,selected:['body','records']},report,end,'off-1',true);
  assert.equal(wrapped.offline,true);
  assert.match(wrapped.sections[0][0],/本机离线综合分析/);
});
