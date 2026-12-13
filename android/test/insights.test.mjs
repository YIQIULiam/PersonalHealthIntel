import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyJournal,mergeDays} from '../app/src/main/assets/journal.mjs';
import {analysisInput,analysisReport} from '../app/src/main/assets/insights.mjs';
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
