export const csvTemplate = `date,resting_hr,avg_hr,hrv_ms,sleep_total_mins,deep_sleep_mins,rem_sleep_mins,light_sleep_mins,spo2_avg,steps,active_calories,exercise_mins
`;

const FIELD_DEFS = [
  {
    key: 'date',
    aliases: ['date', '日期', 'day', 'time', '时间', 'startdate', 'start_date', 'datetime', 'date_time', 'recorddate', 'record_date', '记录日期', '测量日期'],
  },
  {
    key: 'steps',
    aliases: ['steps', 'stepcount', 'step_count', 'totalsteps', 'total_steps', '步数', '总步数'],
  },
  {
    key: 'sleepTotalMins',
    aliases: ['sleep_total_mins', 'sleep_total_min', 'sleep_total_minutes', 'sleeptotalmins', 'sleeptotal', 'sleepduration', 'sleep_duration', 'sleepdurationmins', 'sleep_duration_mins', 'sleep', '总睡眠', '睡眠时长', '睡眠分钟', '睡眠小时', '总睡眠时长'],
  },
  {
    key: 'deepSleepMins',
    aliases: ['deep_sleep_mins', 'deep_sleep_min', 'deepsleepmins', 'deepsleep', 'deep_sleep', '深睡', '深度睡眠', '深睡时长', '深睡分钟'],
  },
  {
    key: 'remSleepMins',
    aliases: ['rem_sleep_mins', 'rem_sleep_min', 'remsleepmins', 'remsleep', 'rem_sleep', 'rem', '快速眼动', '快速眼动睡眠'],
  },
  {
    key: 'lightSleepMins',
    aliases: ['light_sleep_mins', 'light_sleep_min', 'lightsleepmins', 'lightsleep', 'light_sleep', 'coresleep', 'core_sleep', '浅睡', '核心睡眠', '浅睡分钟'],
  },
  {
    key: 'restingHeartRate',
    aliases: ['resting_hr', 'restingheartrate', 'resting_heart_rate', 'resthr', 'rhr', '静息心率'],
  },
  {
    key: 'hrvMs',
    aliases: ['hrv_ms', 'hrvms', 'hrv', 'sdnn', 'rmssd', 'heartratevariability', 'heart_rate_variability', 'hrvsdnn', '心率变异性'],
  },
  {
    key: 'spo2Avg',
    aliases: ['spo2_avg', 'spo2avg', 'spo2', 'oxygen', 'oxygensaturation', 'oxygen_saturation', 'bloodoxygen', '血氧', '平均血氧', '血氧饱和度'],
  },
  {
    key: 'exerciseMins',
    aliases: ['exercise_mins', 'exercise_min', 'exercise_minutes', 'exercisemins', 'exercisetime', 'workoutmins', 'workout_mins', 'workout_minutes', '运动时长', '锻炼分钟', '运动分钟'],
  },
  {
    key: 'activeCalories',
    aliases: ['active_calories', 'activecalories', 'active_energy', 'activeenergy', 'calories', 'kcal', '活动热量', '卡路里', '活动千卡', '热量'],
  },
];

const OUTPUT_KEYS = [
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
];

const ADDITIVE_KEYS = new Set(['steps', 'exerciseMins', 'activeCalories']);

export function parseWearables(text) {
  if (typeof text !== 'string') {
    throw new Error('输入必须为文本字符串');
  }
  const clean = text.replace(/\uFEFF/g, '');
  if (clean.trim() === '') {
    throw new Error('无法解析：内容为空');
  }
  const trimmed = clean.replace(/^\s+/, '');
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    return parseJSONText(trimmed);
  }
  return parseCSVText(clean);
}

function parseCSVText(clean) {
  const delimiter = detectDelimiter(clean);
  const rows = tokenizeRows(clean, delimiter);
  if (rows.length < 2) {
    throw new Error('CSV 至少需要表头行和 1 行数据');
  }

  const headers = rows[0].map(normalizeHeader);
  const columns = resolveColumns(headers);
  if (!columns.date) {
    throw new Error('未找到日期列（请包含 date 或 日期 表头）');
  }

  const byDate = new Map();
  for (let i = 1; i < rows.length; i += 1) {
    const cells = rows[i];
    const day = normalizeDate(cellValue(cells, columns.date));
    if (!day) continue;
    mergeMetrics(byDate, day, collectMetrics(cells, columns));
  }
  return finalize(byDate);
}

function parseJSONText(trimmed) {
  let root;
  try {
    root = JSON.parse(trimmed);
  } catch (error) {
    throw new Error('JSON 解析失败：格式无效');
  }

  let items;
  if (Array.isArray(root)) {
    items = root;
  } else if (root && typeof root === 'object' && Array.isArray(root.data)) {
    items = root.data;
  } else if (root && typeof root === 'object' && Array.isArray(root.metrics)) {
    items = root.metrics;
  } else if (root && typeof root === 'object' && Array.isArray(root.records)) {
    items = root.records;
  } else {
    throw new Error('JSON 需为记录数组或包含 data/metrics/records 数组字段');
  }

  const byDate = new Map();
  const schemas = new Map();
  for (const item of items) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
    const keys = Object.keys(item);
    const cells = keys.map((key) => item[key]);
    const schema = JSON.stringify(keys);
    let columns = schemas.get(schema);
    if (!columns) {
      columns = resolveColumns(keys.map(normalizeHeader));
      if (schemas.size < 32) schemas.set(schema, columns);
    }
    if (!columns.date) continue;

    const day = normalizeDate(cellValue(cells, columns.date));
    if (!day) continue;
    mergeMetrics(byDate, day, collectMetrics(cells, columns));
  }
  return finalize(byDate);
}

function finalize(byDate) {
  if (byDate.size === 0) {
    throw new Error('未识别到有效的穿戴设备数据，请检查日期与指标字段');
  }
  return Array.from(byDate.keys())
    .sort()
    .map((date) => {
      const metrics = byDate.get(date);
      const result = { date };
      for (const key of OUTPUT_KEYS) {
        if (metrics[key] !== undefined) result[key] = metrics[key];
      }
      return result;
    });
}

function collectMetrics(cells, columns) {
  const metrics = {};
  const read = (key) => cellValue(cells, columns[key]);
  const hint = (key) => (columns[key] ? columns[key].header : '');

  let n = toNumber(read('steps'));
  if (n !== null) {
    const value = roundInt(n);
    if (value >= 0 && value <= 200000) metrics.steps = value;
  }

  n = toNumber(read('restingHeartRate'));
  if (n !== null && n >= 20 && n <= 250) metrics.restingHeartRate = cleanNumber(n);

  n = toNumber(read('hrvMs'));
  if (n !== null && n > 0 && n <= 1000) metrics.hrvMs = cleanNumber(n);

  const sleepTotal = sleepMinutes(read('sleepTotalMins'), hint('sleepTotalMins'));
  if (sleepTotal !== null) metrics.sleepTotalMins = sleepTotal;

  const deepSleep = sleepMinutes(read('deepSleepMins'), hint('deepSleepMins'));
  if (deepSleep !== null) metrics.deepSleepMins = deepSleep;

  const remSleep = sleepMinutes(read('remSleepMins'), hint('remSleepMins'));
  if (remSleep !== null) metrics.remSleepMins = remSleep;

  const lightSleep = sleepMinutes(read('lightSleepMins'), hint('lightSleepMins'));
  if (lightSleep !== null) metrics.lightSleepMins = lightSleep;

  n = toNumber(read('spo2Avg'));
  if (n !== null) {
    const value = n <= 1.5 ? n * 100 : n;
    if (value >= 50 && value <= 100) metrics.spo2Avg = roundTo(value, 2);
  }

  n = toNumber(read('exerciseMins'));
  if (n !== null) {
    const value = roundInt(n);
    if (value >= 0 && value <= 1440) metrics.exerciseMins = value;
  }

  n = toNumber(read('activeCalories'));
  if (n !== null && n >= 0 && n <= 20000) metrics.activeCalories = cleanNumber(n);

  return metrics;
}

function mergeMetrics(byDate, day, metrics) {
  if (Object.keys(metrics).length === 0) return;
  let target = byDate.get(day);
  if (!target) {
    target = {};
    byDate.set(day, target);
  }
  for (const key of Object.keys(metrics)) {
    if (ADDITIVE_KEYS.has(key) && target[key] !== undefined) {
      target[key] += metrics[key];
    } else {
      target[key] = metrics[key];
    }
  }
}

function resolveColumns(headers) {
  const used = new Set();
  const result = {};

  for (const def of FIELD_DEFS) {
    for (const alias of def.aliases) {
      const index = headers.findIndex((header, i) => !used.has(i) && header === alias);
      if (index !== -1) {
        result[def.key] = { index, header: headers[index] };
        used.add(index);
        break;
      }
    }
  }

  const pairs = [];
  FIELD_DEFS.forEach((def, order) => {
    for (const alias of def.aliases) {
      pairs.push({ def, alias, order });
    }
  });
  pairs.sort((a, b) => b.alias.length - a.alias.length || a.order - b.order);

  for (const pair of pairs) {
    if (result[pair.def.key]) continue;
    for (let i = 0; i < headers.length; i += 1) {
      if (used.has(i)) continue;
      if (headers[i].startsWith(pair.alias)) {
        result[pair.def.key] = { index: i, header: headers[i] };
        used.add(i);
        break;
      }
    }
  }
  return result;
}

function cellValue(cells, column) {
  if (!column) return undefined;
  return column.index < cells.length ? cells[column.index] : undefined;
}

function normalizeHeader(value) {
  return String(value == null ? '' : value)
    .replace(/\uFEFF/g, '')
    .trim()
    .replace(/^["'\s]+|["'\s]+$/g, '')
    .toLowerCase()
    .replace(/\s+/g, '')
    .replace(/-/g, '_');
}

function detectDelimiter(text) {
  let inQuotes = false;
  const counts = { ',': 0, ';': 0, '\t': 0 };
  for (let i = 0; i < text.length; i += 1) {
    const char = text[i];
    if (char === '"') {
      if (inQuotes && text[i + 1] === '"') {
        i += 1;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (!inQuotes) {
      if (char === '\n' || char === '\r') break;
      if (Object.prototype.hasOwnProperty.call(counts, char)) counts[char] += 1;
    }
  }
  if (counts['\t'] > 0) return '\t';
  if (counts[';'] > 0 && counts[','] === 0) return ';';
  return ',';
}

function tokenizeRows(text, delimiter) {
  const rows = [];
  let row = [];
  let cell = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i += 1) {
    const char = text[i];
    if (char === '"') {
      if (inQuotes) {
        if (text[i + 1] === '"') {
          cell += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else if (cell.trim() === '') {
        inQuotes = true;
        cell = '';
      } else {
        cell += char;
      }
    } else if (!inQuotes && char === delimiter) {
      row.push(cell.trim());
      cell = '';
    } else if (!inQuotes && (char === '\n' || char === '\r')) {
      row.push(cell.trim());
      rows.push(row);
      row = [];
      cell = '';
      if (char === '\r' && text[i + 1] === '\n') i += 1;
    } else {
      cell += char;
    }
  }

  if (inQuotes) throw new Error('CSV 存在未闭合的引号，请检查文件是否完整');
  if (row.length > 0 || cell !== '') {
    row.push(cell.trim());
    rows.push(row);
  }

  return rows.filter((items) => items.some((item) => item.trim() !== ''));
}

function toNumber(value) {
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : null;
  }
  if (typeof value !== 'string') return null;

  let text = value.replace(/\uFEFF/g, '').trim();
  if (text === '') return null;
  text = text.replace(/^["'\s]+|["'\s]+$/g, '').trim();
  if (text === '') return null;

  const lowered = text.toLowerCase();
  if (['null', 'undefined', 'nan', 'n/a', 'na', '-', '--', 'none'].includes(lowered)) {
    return null;
  }

  text = text
    .replace(/[%,，％]/g, '')
    .replace(/\s+/g, '');
  if (text === '') return null;

  if (!/^[+-]?(?:\d+\.?\d*|\.\d+)$/.test(text)) return null;
  const number = Number(text);
  return Number.isFinite(number) ? number : null;
}

function sleepMinutes(value, hint) {
  const number = toNumber(value);
  if (number === null || number <= 0) return null;

  const normalizedHint = String(hint == null ? '' : hint).toLowerCase();
  const hasMinutesUnit = normalizedHint.includes('min') || normalizedHint.includes('分钟');
  const hasHoursUnit = normalizedHint.includes('hour')
    || normalizedHint.includes('小时')
    || /(^|_)hrs?(_|$)/.test(normalizedHint);

  let minutes = number;
  if (hasHoursUnit && !hasMinutesUnit) {
    minutes = number * 60;
  } else if (!hasMinutesUnit && !hasHoursUnit && number <= 20) {
    minutes = number * 60;
  }

  const rounded = roundInt(minutes);
  if (rounded <= 0 || rounded > 1440) return null;
  return rounded;
}

function normalizeDate(value) {
  if (typeof value !== 'string') return null;

  let text = value.replace(/\uFEFF/g, '').trim();
  if (text === '') return null;
  text = text.replace(/^["'\s]+|["'\s]+$/g, '').trim();
  if (text === '') return null;

  text = text
    .replace(/[年月]/g, '-')
    .replace(/日/g, '')
    .replace(/[／/]/g, '-')
    .replace(/[.。]/g, '-');

  const token = text.split(/[T\s]/)[0].replace(/[,，]+$/, '');
  let match = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(token);
  if (!match) match = /^(\d{4})(\d{2})(\d{2})$/.exec(token);
  if (!match) return null;

  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (year < 1970 || year > 2100) return null;
  if (month < 1 || month > 12 || day < 1) return null;

  const leap = (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
  const daysInMonth = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (day > daysInMonth[month - 1]) return null;

  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

function roundInt(number) {
  const value = Math.round(number);
  return value === 0 ? 0 : value;
}

function roundTo(number, digits) {
  const factor = 10 ** digits;
  const value = Math.round(number * factor) / factor;
  return value === 0 ? 0 : value;
}

function cleanNumber(number) {
  return number === 0 ? 0 : number;
}
