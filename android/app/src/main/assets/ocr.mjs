// 100% offline local fallback parser for medical lab reports, diagnoses & prescriptions.
// Users can paste text copied from hospital WeChat mini-programs or system image text extraction (小布识屏 / 识图复制)
// whenever the remote API is unreachable or returning errors.

const KNOWN_UNITS = '(?:mmol/L|μmol/L|umol/L|mg/dL|g/L|U/L|IU/L|mIU/L|ng/mL|pg/mL|μg/L|ug/L|10\\^9/L|×10\\^9/L|10\\^12/L|%|fL|pg|mmHg|次/分|bpm)';

export function inferFromFiles(files, today) {
  const result = { date: '', kind: '', hospital: '' };
  const joined = (files || []).map(f => `${f.name || ''} ${f.label || ''}`).join(' ');
  const dm = joined.match(/(20\d{2})[-_./年]?(1[0-2]|0[1-9])[-_./月]?([12]\d|3[01]|0[1-9])/);
  if (dm) {
    const candidate = `${dm[1]}-${dm[2]}-${dm[3]}`;
    if (!today || candidate <= today) result.date = candidate;
  }
  if (/体检/.test(joined)) result.kind = '体检报告';
  else if (/处方|用药/.test(joined)) result.kind = '处方';
  else if (/CT|核磁|MRI|超声|B超|彩超|X线|影像/.test(joined)) result.kind = '影像检查';
  else if (/血常规|生化|检验|化验|甲功|尿常规/.test(joined)) result.kind = '检验单';
  else if (/门诊|病历/.test(joined)) result.kind = '门诊病历';
  return result;
}

export function parseOfflineMedicalText(rawText, today) {
  const text = String(rawText || '').replace(/\r/g, '\n').trim();
  if (!text) return { date: '', kind: '', hospital: '', department: '', diagnosis: '', notes: '', labs: [], meds: [] };

  let date = '';
  const dateMatch = text.match(/(20\d{2})\s*[-/.年]\s*(1[0-2]|0?[1-9])\s*[-/.月]\s*([12]\d|3[01]|0?[1-9])/);
  if (dateMatch) {
    const d = `${dateMatch[1]}-${String(dateMatch[2]).padStart(2, '0')}-${String(dateMatch[3]).padStart(2, '0')}`;
    if (!today || d <= today) date = d;
  }

  let hospital = '';
  const hospMatch = text.match(/[\u4e00-\u9fa5]{2,14}(?:大学附属[\u4e00-\u9fa5]{1,10})?(?:人民医院|中心医院|第一医院|第二医院|中医院|妇幼保健院|总医院|医院|体检中心)/);
  if (hospMatch) hospital = hospMatch[0];

  let department = '';
  const deptMatch = text.match(/(?:科室|送检科室)\s*[:：]\s*([\u4e00-\u9fa5A-Za-z]{2,12})/)
    || text.match(/(内分泌科|心内科|消化内科|呼吸内科|神经内科|肾内科|骨科|体检中心|检验科|内科|外科|全科|妇科|儿科|皮肤科|眼科|口腔科)/);
  if (deptMatch) department = deptMatch[1];

  let diagnosis = '';
  const diagMatch = text.match(/(?:临床诊断|初步诊断|诊断|体检结论|结论|印象)\s*[:：]\s*([^\n]{2,120})/);
  if (diagMatch) diagnosis = diagMatch[1].trim();

  let kind = '';
  if (/体检报告|健康体检/.test(text)) kind = '体检报告';
  else if (/处方笺|Rp|处方/.test(text)) kind = '处方';
  else if (/门诊病历|主诉/.test(text)) kind = '门诊病历';
  else if (/影像所见|CT|核磁|超声/.test(text)) kind = '影像检查';
  else kind = '检验单';

  const labs = [];
  const meds = [];
  const seenLabs = new Set();
  const lines = text.split('\n').map(l => l.trim()).filter(Boolean);

  // Match tabular or colon-separated lab lines: e.g. "尿酸(UA)  486.0 ↑  μmol/L  208-428"
  const labRegex = new RegExp(
    `^([\\u4e00-\\u9fa5A-Za-z0-9()（）\\-/%·]{2,26})[\\s:：\\t]+([<>≤≥+-]?\\d+(?:\\.\\d+)?|阴性|阳性|弱阳性|\\+-)[\\s]*([↑↓HL偏高低异常危急]*)?(?:[\\s\\t]+(${KNOWN_UNITS}))?(?:[\\s\\t]+(?:参考(?:范围|区间)?[:：]?)?([<>≤≥]?\\d+(?:\\.\\d+)?(?:\\s*[-~～]\\s*\\d+(?:\\.\\d+)?)?))?`
  );

  for (const line of lines) {
    if (/^(?:姓名|性别|年龄|床号|住院号|门诊号|条码|标本|日期|时间|报告日期|采样时间|审核|医生|医院|科室|诊断|主诉)/.test(line)) continue;

    // Prescription medication heuristic
    const medMatch = line.match(/^(?:\d+[.、]\s*)?([\u4e00-\u9fa5A-Za-z0-9]{2,18}(?:片|胶囊|颗粒|口服液|注射液|滴眼液|软膏|分散片|缓释片))\s*(.*)$/);
    if (medMatch) {
      const rest = medMatch[2] || '';
      const dose = (rest.match(/\d+(?:\.\d+)?\s*(?:mg|g|ml|mL|ug|μg|IU|片|粒|袋)/i) || [''])[0];
      const freq = (rest.match(/每日[一二三四1-4]次|一天[一二三四1-4]次|qd|bid|tid|qn|每晚一次|睡前/i) || [''])[0];
      meds.push({ name: medMatch[1], dose, frequency: freq });
      continue;
    }

    const m = line.match(labRegex);
    if (!m) continue;
    const name = m[1].trim();
    const value = m[2].trim();
    if (/^\d+$/.test(name) || name.length < 2) continue;
    const flagToken = (m[3] || '') + ' ' + line;
    let flag = '未标注';
    if (/危急/.test(flagToken)) flag = '危急';
    else if (/↑|偏高|\bH\b/.test(flagToken)) flag = '偏高';
    else if (/↓|偏低|\bL\b/.test(flagToken)) flag = '偏低';
    else if (/阳性/.test(value)) flag = '异常';
    else if (/正常|阴性/.test(flagToken)) flag = '正常';

    const unit = (m[4] || '').trim();
    const ref = (m[5] || '').trim();
    const key = `${name}|${value}`;
    if (!seenLabs.has(key) && labs.length < 100) {
      seenLabs.add(key);
      labs.push({ name, value, unit, ref, flag });
    }
  }

  // Fallback notes snippet
  const notes = text.replace(/\s+/g, ' ').slice(0, 260);
  return { date, kind, hospital, department, diagnosis, notes, labs, meds };
}
