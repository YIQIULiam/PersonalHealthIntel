import test from 'node:test';
import assert from 'node:assert/strict';

import { parseWearables, csvTemplate } from '../app/src/main/assets/wearable.mjs';

const ALLOWED_KEYS = new Set([
  'date',
  'steps',
  'sleepTotalMins',
  'deepSleepMins',
  'remSleepMins',
  'lightSleepMins',
  'restingHeartRate',
  'hrvMs',
  'spo2Avg',
  'exerciseMins',
  'activeCalories',
]);

test('空白模板只含表头，填充后可解析且日期升序', () => {
  assert.equal(csvTemplate.trim().split('\n').length, 1);
  const rows = parseWearables(csvTemplate + '2026-12-11,61,74,48.5,445,98,92,255,97.5,8640,420,38\n2026-12-12,63,76,42.0,395,72,83,240,97.0,6320,340,25\n2026-12-13,59,72,53.2,470,112,104,254,98.0,10250,510,46');

  assert.equal(rows.length, 3);
  assert.deepEqual(rows.map((row) => row.date), ['2026-12-11', '2026-12-12', '2026-12-13']);
  assert.deepEqual(rows[0], {
    date: '2026-12-11',
    steps: 8640,
    sleepTotalMins: 445,
    deepSleepMins: 98,
    remSleepMins: 92,
    lightSleepMins: 255,
    restingHeartRate: 61,
    hrvMs: 48.5,
    spo2Avg: 97.5,
    exerciseMins: 38,
    activeCalories: 420,
  });
  assert.equal(rows[1].hrvMs, 42);
  assert.equal(rows[1].spo2Avg, 97);
  assert.equal(rows[2].steps, 10250);
  assert.ok(!('avgHeartRate' in rows[0]));

  for (const row of rows) {
    for (const key of Object.keys(row)) {
      assert.ok(ALLOWED_KEYS.has(key), `unexpected key ${key}`);
    }
    assert.match(row.date, /^\d{4}-\d{2}-\d{2}$/);
    assert.ok(Number.isInteger(row.steps));
    assert.ok(Number.isInteger(row.sleepTotalMins));
    assert.ok(Number.isInteger(row.deepSleepMins));
    assert.ok(Number.isInteger(row.remSleepMins));
    assert.ok(Number.isInteger(row.lightSleepMins));
    assert.ok(Number.isInteger(row.exerciseMins));
    assert.equal(typeof row.restingHeartRate, 'number');
    assert.equal(typeof row.hrvMs, 'number');
    assert.equal(typeof row.spo2Avg, 'number');
    assert.equal(typeof row.activeCalories, 'number');
  }
});

test('BOM、CRLF、引号字段、千分位与字段内换行', () => {
  const text = '\uFEFFdate,steps,active_calories,notes\r\n'
    + '"2026-12-13","8,640","420.5","morning, walk"\r\n'
    + '2026-12-12,3200,,"line1\nline2"\r\n';

  const rows = parseWearables(text);
  assert.deepEqual(rows, [
    { date: '2026-12-12', steps: 3200 },
    { date: '2026-12-13', steps: 8640, activeCalories: 420.5 },
  ]);
  assert.ok(!('activeCalories' in rows[0]));
});

test('中文列名、小时换算、百分比血氧与缺失字段省略', () => {
  const text = `日期,步数,睡眠时长,深睡,快速眼动,浅睡,静息心率,心率变异性,血氧,运动时长,活动热量
2026-12-10,"10,250",7.5,1.8,1.5,4.2,59,53.2,"98%",46,510
2026-12-11,6320,,,,,63,,,,`;

  const rows = parseWearables(text);
  assert.equal(rows.length, 2);
  assert.deepEqual(rows[0], {
    date: '2026-12-10',
    steps: 10250,
    sleepTotalMins: 450,
    deepSleepMins: 108,
    remSleepMins: 90,
    lightSleepMins: 252,
    restingHeartRate: 59,
    hrvMs: 53.2,
    spo2Avg: 98,
    exerciseMins: 46,
    activeCalories: 510,
  });
  assert.deepEqual(rows[1], {
    date: '2026-12-11',
    steps: 6320,
    restingHeartRate: 63,
  });

  for (const key of ['sleepTotalMins', 'deepSleepMins', 'remSleepMins', 'lightSleepMins', 'hrvMs', 'spo2Avg', 'exerciseMins', 'activeCalories']) {
    assert.ok(!(key in rows[1]), `${key} should be omitted`);
  }
});

test('重复日期合并：累计字段求和、瞬时字段取最后一个有效值', () => {
  const text = `date,steps,active_calories,exercise_mins,resting_hr,sleep_total_mins
2026-12-12,1000,100,10,60,400
2026-12-12,2000,50,5,62,
2026-12-11,3000`;

  assert.deepEqual(parseWearables(text), [
    { date: '2026-12-11', steps: 3000 },
    {
      date: '2026-12-12',
      steps: 3000,
      sleepTotalMins: 400,
      restingHeartRate: 62,
      exerciseMins: 15,
      activeCalories: 150,
    },
  ]);
});

test('非法日期与越界值被清洗，整行无效时跳过', () => {
  const text = `date,steps,resting_hr,hrv_ms,spo2_avg,sleep_total_mins,exercise_mins,active_calories
2026-02-29,100,60,40,97,400,20,200
2026-12-13,-5,0,-3,150,2000,5000,-10
2026-12-14,5000,300,2000,20,100,10,100
2026-12-15,999999999,60,40,97,400,20,200`;

  const rows = parseWearables(text);
  assert.deepEqual(rows, [
    {
      date: '2026-12-14',
      steps: 5000,
      sleepTotalMins: 100,
      exerciseMins: 10,
      activeCalories: 100,
    },
    {
      date: '2026-12-15',
      sleepTotalMins: 400,
      restingHeartRate: 60,
      hrvMs: 40,
      spo2Avg: 97,
      exerciseMins: 20,
      activeCalories: 200,
    },
  ]);
  assert.ok(!('restingHeartRate' in rows[0]));
  assert.ok(!('hrvMs' in rows[0]));
  assert.ok(!('spo2Avg' in rows[0]));
  assert.ok(!('steps' in rows[1]));

  assert.deepEqual(parseWearables('date,steps\n2024-02-29,100'), [
    { date: '2024-02-29', steps: 100 },
  ]);
  assert.throws(
    () => parseWearables('date,steps\n2026-02-30,100\n2026-12-13,-5'),
    /未识别到有效的穿戴设备数据/,
  );
});

test('多种日期写法、时区时间戳与小时列', () => {
  const text = `date,steps,sleep_total_hours,deep_sleep_hours,spo2_avg
2026年12月13日 07:30,100,7.5,1.5,0.97
2026/12/14,200,8,1.8,98
2026.12.15,300,7,1.2,97.5
20261216,400,6,1,96
2026-12-17T23:59:59+08:00,500,5,0.8,95`;

  assert.deepEqual(parseWearables(text), [
    { date: '2026-12-13', steps: 100, sleepTotalMins: 450, deepSleepMins: 90, spo2Avg: 97 },
    { date: '2026-12-14', steps: 200, sleepTotalMins: 480, deepSleepMins: 108, spo2Avg: 98 },
    { date: '2026-12-15', steps: 300, sleepTotalMins: 420, deepSleepMins: 72, spo2Avg: 97.5 },
    { date: '2026-12-16', steps: 400, sleepTotalMins: 360, deepSleepMins: 60, spo2Avg: 96 },
    { date: '2026-12-17', steps: 500, sleepTotalMins: 300, deepSleepMins: 48, spo2Avg: 95 },
  ]);
});

test('JSON 数组、数值字符串、小数血氧与重复行合并', () => {
  const input = JSON.stringify([
    {
      date: '2026-12-13',
      steps: 8640,
      sleepTotalMins: 445,
      deepSleepMins: 98,
      remSleepMins: 92,
      lightSleepMins: 255,
      restingHeartRate: '61',
      hrvMs: '48.5',
      spo2Avg: 0.975,
      exerciseMins: '38',
      activeCalories: '420',
    },
    { date: '2026-12-12', steps: '6,320', activeCalories: 340 },
    { date: '2026-12-11', steps: 0 },
    { date: '13/12/2026', steps: 100 },
    { date: '2026-12-14', steps: -100 },
  ]);

  assert.deepEqual(parseWearables(input), [
    { date: '2026-12-11', steps: 0 },
    { date: '2026-12-12', steps: 6320, activeCalories: 340 },
    {
      date: '2026-12-13',
      steps: 8640,
      sleepTotalMins: 445,
      deepSleepMins: 98,
      remSleepMins: 92,
      lightSleepMins: 255,
      restingHeartRate: 61,
      hrvMs: 48.5,
      spo2Avg: 97.5,
      exerciseMins: 38,
      activeCalories: 420,
    },
  ]);

  assert.deepEqual(
    parseWearables('[{"date":"2026-12-13","steps":100,"restingHeartRate":60},{"date":"2026-12-13","steps":200,"restingHeartRate":62,"sleepTotalMins":400}]'),
    [{ date: '2026-12-13', steps: 300, sleepTotalMins: 400, restingHeartRate: 62 }],
  );
});

test('JSON data/metrics/records 包装与中文键', () => {
  assert.deepEqual(
    parseWearables(JSON.stringify({ metrics: [{ 日期: '2026/12/10', 步数: '5,000', 血氧: '97%', sleep_duration: 7.5 }] })),
    [{ date: '2026-12-10', steps: 5000, sleepTotalMins: 450, spo2Avg: 97 }],
  );
  assert.deepEqual(
    parseWearables('{"records":[{"date":"2026-12-09","steps":100}]}'),
    [{ date: '2026-12-09', steps: 100 }],
  );
  assert.deepEqual(
    parseWearables('{"data":[{"date":"2026-12-08","exercise_mins":30}]}'),
    [{ date: '2026-12-08', exerciseMins: 30 }],
  );
});

test('分号与制表符分隔', () => {
  assert.deepEqual(
    parseWearables('日期;步数;静息心率\n"2026-12-13";"1,234";60'),
    [{ date: '2026-12-13', steps: 1234, restingHeartRate: 60 }],
  );
  assert.deepEqual(
    parseWearables('date\tsteps\r\n2026-12-13\t1234\r\n'),
    [{ date: '2026-12-13', steps: 1234 }],
  );
});

test('完全无效输入抛出中文 Error', () => {
  assert.throws(() => parseWearables(null), /输入必须为文本字符串/);
  assert.throws(() => parseWearables('\uFEFF  \r\n\t'), /无法解析：内容为空/);
  assert.throws(() => parseWearables('date,steps'), /CSV 至少需要表头行和 1 行数据/);
  assert.throws(() => parseWearables('steps,calories\n100,200'), /未找到日期列/);
  assert.throws(() => parseWearables('date,steps\n2026-13-01,100'), /未识别到有效的穿戴设备数据/);
  assert.throws(() => parseWearables('date,steps\n2026-12-13,abc'), /未识别到有效的穿戴设备数据/);
  assert.throws(() => parseWearables('{bad json'), /JSON 解析失败：格式无效/);
  assert.throws(() => parseWearables('{"foo": []}'), /JSON 需为记录数组/);
  assert.throws(() => parseWearables('[]'), /未识别到有效的穿戴设备数据/);

  for (const fn of [
    () => parseWearables('date,steps'),
    () => parseWearables('date,steps\n2026-13-01,100'),
    () => parseWearables('{bad json'),
  ]) {
    try {
      fn();
      assert.fail('expected an Error');
    } catch (error) {
      assert.ok(error instanceof Error);
      assert.match(error.message, /[\u4e00-\u9fa5]/);
    }
  }
});
