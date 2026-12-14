import { test } from 'node:test';
import assert from 'node:assert/strict';
import { inferFromFiles, parseOfflineMedicalText } from '../app/src/main/assets/ocr.mjs';

test('inferFromFiles extracts date and document kind from attachment filenames', () => {
  const res = inferFromFiles(
    [{ name: '20260410_血常规检验报告.pdf', type: 'PDF' }],
    '2026-12-14'
  );
  assert.equal(res.date, '2026-04-10');
  assert.equal(res.kind, '检验单');

  const future = inferFromFiles([{ name: '2099-01-01_体检报告.jpg' }], '2026-12-14');
  assert.equal(future.date, '');
  assert.equal(future.kind, '体检报告');
});

test('parseOfflineMedicalText extracts visit metadata, labs and prescriptions from pasted report text', () => {
  const sample = `
    报告日期：2026年4月10日
    北京协和医院 科室：内分泌科
    临床诊断：高尿酸血症
    尿酸(UA)  486.0 ↑  μmol/L  208-428
    空腹血糖  5.12  mmol/L  3.9-6.1
    低密度脂蛋白  3.80 偏高 mmol/L  <3.37
    1. 碳酸氢钠片 0.5g 每日三次
  `;
  const parsed = parseOfflineMedicalText(sample, '2026-12-14');
  assert.equal(parsed.date, '2026-04-10');
  assert.equal(parsed.hospital, '北京协和医院');
  assert.equal(parsed.department, '内分泌科');
  assert.equal(parsed.diagnosis, '高尿酸血症');
  assert.equal(parsed.labs.length, 3);
  assert.equal(parsed.labs[0].name, '尿酸(UA)');
  assert.equal(parsed.labs[0].value, '486.0');
  assert.equal(parsed.labs[0].flag, '偏高');
  assert.equal(parsed.labs[0].unit, 'μmol/L');
  assert.equal(parsed.labs[0].ref, '208-428');
  assert.equal(parsed.meds.length, 1);
  assert.equal(parsed.meds[0].name, '碳酸氢钠片');
  assert.equal(parsed.meds[0].dose, '0.5g');
  assert.equal(parsed.meds[0].frequency, '每日三次');
});
