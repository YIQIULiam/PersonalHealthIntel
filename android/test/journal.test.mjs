import { test } from 'node:test';
import assert from 'node:assert/strict';
import { dayKey, range, shift, loadJournal, emptyJournal, update, validate, mergeDays, recentSeries, average,
  summarize, hasEntry, bmi, labHistory } from '../app/src/main/assets/journal.mjs';
import { renderPage } from '../app/src/main/assets/views.mjs';
import { renderSheet } from '../app/src/main/assets/sheets.mjs';
import { parseWearables } from '../app/src/main/assets/wearable.mjs';

const date = '2024-03-01';
const initial = emptyJournal();
const state = {day:date,today:date,tab:'today',query:'',filter:'全部',key:'steps',count:7};
test('本地自然日与闰年，无 UTC 跨日',()=>{
  assert.equal(dayKey(new Date(2024,2,1,0,5)),date);
  assert.deepEqual(range(date,3),['2024-02-28','2024-02-29',date]);
  assert.equal(shift('2024-01-01',-1),'2023-12-31');
});
test('没有默认测量值，不能把损坏的档案当成空数据',()=>{
  assert.deepEqual(loadJournal(''),initial);
  assert.equal(bmi(initial.profile),'');
  assert.equal(bmi({height:170,weight:68}),'23.5');
  for (const invalid of ['null',null,'{"version":2}','{','{}']) assert.throws(()=>loadJournal(invalid));
});
test('新建、更新、删除不改变旧快照，按日期排序',()=>{
  const a = {id:'1',date,name:'头晕',severity:4};
  let j = update(initial,'symptom',a);
  assert.ok(hasEntry(j,date));
  j = update(j,'symptom',{...a,id:'2',date:'2024-01-01'});
  j = update(j,'symptom',{...a,severity:8});
  assert.equal(j.symptoms.length,2);
  assert.equal(j.symptoms[0].severity,8);
  assert.equal(initial.symptoms.length,0);
  assert.equal(update(j,'symptom',a,true).symptoms.length,1);
  assert.deepEqual(loadJournal(JSON.stringify(j)),j);
});
test('未做选择和无效的日期不能入库',()=>{
  for(const kind of ['check','metric','med','symptom']) assert.throws(()=>validate({date},kind));
  assert.throws(()=>validate({date:'2023-02-29',steps:100},'metric'));
  assert.throws(()=>validate({date:shift(dayKey(),1),steps:100},'metric'));
  assert.throws(()=>validate({date,kind:'检验单',labs:[{name:'尿酸'}]},'record'));
  assert.throws(()=>validate({date,kind:'检验单',labs:[]},'record'));
  validate({date,kind:'检验单',labs:[],file:{id:'1'}},'record');
  validate({date,kind:'门诊病历',labs:[],files:[{id:'1',type:'图片',label:'门诊病历'},{id:'2',type:'PDF',label:'检验单'}]},'record');
  validate({date,kind:'门诊病历',diagnosis:'急性上呼吸道感染',labs:[],files:[]},'record');
});
test('零步计入均值，缺测和窗口外数据不参与',()=>{
  const j = mergeDays(initial,[{date,steps:0},{date:'2024-02-25',steps:400},{date:'2023-01-01',steps:9000}]);
  assert.equal(average(recentSeries(j,'steps',date,7)),200);
  assert.equal(average(recentSeries(j,'steps',date,2)),0);
  assert.equal(average(recentSeries(j,'hrvMs',date,7)),null);
});
test('表格可重复导入，同日未提供字段保持不变，整批校验',()=>{
  const j = mergeDays(initial,[{date,steps:500,sleepTotalMins:300}]);
  const rows = parseWearables('date,steps\n2024-03-01,800');
  const j2 = mergeDays(j,rows);
  assert.deepEqual(mergeDays(j2,rows),j2);
  assert.equal(j2.days[date].sleepTotalMins,300);
  assert.throws(()=>mergeDays(j,[{date,steps:10},{date,deepSleepMins:350}]));
  assert.equal(j.days[date].steps,500);
  for(const steps of [-1,1.5,Infinity,NaN]) assert.throws(()=>mergeDays(j,[{date,steps}]));
  assert.throws(()=>parseWearables('date,steps\n2024-03-01,"900'));
});
test('就诊摘要按日聚合且独立于后来修改',()=>{
  const j = mergeDays(initial,[{date,steps:0}]);
  const r = summarize(j,date,7);
  assert.equal(r.start,'2024-02-24');
  assert.match(r.sections[1][1][0],/平均 0 步/);
  const saved = update(j,'report',{...r,id:'1'});
  assert.equal(update(saved,'metric',j.days[date],true).reports.length,1);
  assert.ok(summarize(initial,date,7).sections.every(([,lines])=>lines.length===0));
});
test('同名不同单位、缺单位和限定值不进入同一序列',()=>{
  const records = ['4','<5','4.8','5','6'].map((value,i)=>({
    id:String(i),date:shift(date,-i),labs:[{name:'指标',value,unit:['A','A','A','B',''][i]}]
  }));
  const groups = labHistory(records);
  assert.equal(groups.length,1);
  assert.deepEqual(groups[0].points.map(p=>p.value),[4.8,4]);
});
test('所有页面安全显示特殊字符，不将输入作为 HTML 执行',()=>{
  const attack = '"><img src=x onerror=alert(1)>';
  const j = {...initial,profile:{name:attack},meds:[{date,id:'x',active:true,name:attack}]};
  for(const tab of ['today','profile','records','trend']){
    const page = String(renderPage(j,{...state,tab,query:attack}));
    assert.doesNotMatch(page,/<img/);
    if(tab!=='trend') assert.match(page,/&lt;img/);
  }
  const sheet = String(renderSheet(j,state,{kind:'med',item:j.meds[0]}));
  assert.doesNotMatch(sheet,/<img/);
  assert.match(sheet,/&quot;&gt;&lt;img/);
});
