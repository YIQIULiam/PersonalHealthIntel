import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import assert from 'node:assert/strict';

// Exercise the actual SQL literals, not a parallel implementation of the schema.
const source = readFileSync(new URL('../PersonalHealthIntel/Core/Database/SQLiteDatabase.swift',import.meta.url),'utf8');
const ddl = source.match(/let ddl = """([\s\S]*?)"""/)[1];
const upsert = source.match(/func upsertWearableMetrics[\s\S]*?let sql = """([\s\S]*?)"""/)[1];
function run(callback) {
  const db = new DatabaseSync(':memory:');
  try { db.exec('PRAGMA foreign_keys=ON;'+ddl); callback(db); }
  finally { db.close(); }
}
test('Swift SQL 补录单个字段保留当天旧数据，显式零值可覆盖',()=>run(db=>{
  const stmt = db.prepare(upsert);
  const day='2026-12-10';
  const row = (heart,steps,source) => [day,source,heart,null,null,null,null,null,null,null,null,null,null,null,steps,null,null,23];
  stmt.run(...row(64,8432,'CSV_IMPORT'));
  stmt.run(...row(null,0,'MANUAL'));
  const all=db.prepare('select * from wearable_metrics').all();
  assert.equal(all.length,1);
  assert.equal(all[0].resting_hr,64);
  assert.equal(all[0].steps,0);
  assert.equal(all[0].hrv_ms,null);
}));
test('原有九张业务表可以重复初始化，不清除旧记录',()=>run(db=>{
  db.exec("INSERT INTO chat_sessions (title,updated_at) VALUES ('existing',1)");
  db.exec(ddl);
  assert.equal(db.prepare("SELECT count(*) AS n FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").get().n,9);
  assert.equal(db.prepare('SELECT title FROM chat_sessions').get().title,'existing');
}));
test('删除一份病历仅级联删除该份检验结果',()=>run(db=>{
  const rec=db.prepare("INSERT INTO medical_records VALUES (?, 'LAB','2026-12-13','','','','','','','','[]','MANUAL','CONFIRMED',0)");
  const lab=db.prepare("INSERT INTO lab_results VALUES (NULL,?,'','test','test',1,'1','U',NULL,NULL,'','NORMAL','2026-12-13','')");
  for(const id of [1,2]) { rec.run(id); lab.run(id); }
  db.exec('DELETE FROM medical_records WHERE id = 1');
  assert.deepEqual(db.prepare('SELECT medical_record_id FROM lab_results').all().map(r=>r.medical_record_id),[2]);
}));
