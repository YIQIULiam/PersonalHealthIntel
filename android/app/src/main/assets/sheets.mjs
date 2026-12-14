import { html, icon, action, choices, field, dayPicker, numberPicker, ribbon, section, segments } from './ui.mjs';
import { kinds, flags, moods, metrics, typeLabels, pretty, byDate, bmi, display, labHistory, recordFiles } from './journal.mjs';
import { symptomRow, medRow, recordRow, metricSummary, plot } from './views.mjs';
import { analysisSheet } from './insights.mjs';
import { applePanel, appleRange } from './apple.mjs';

const group = (label,body) => html`<div class="group"><h3>${label}</h3>${body}</div>`;
const note = text => html`<p class="hint">${text}</p>`;
const pick = (d,key,title,options,multi=false) => group(title,choices(key,options,d[key],multi));
const other = (key,d,label='补充说明（选填）') => field(key,d[key],label,'text',260);
const unique = list => [...new Set(list.filter(Boolean))];
const custom = (d,key,label,options) => group(label,html`
  ${choices(key,unique([...options,...(d[key] || [])]),d[key],true)}
  <div class="add">${field('extra.'+key,'','自定义'+label)}
  ${action('extra','添加','soft',key)}</div>`);

function check(d) {
  return html`${pick(d,'mood','此刻的感受',moods)}
    ${pick(d,'tags','还有哪些感受？可多选',['放松','专注','愉快','平静','焦虑','压力大','困倦','乏力','有疼痛'],true)}
    ${other('notes',d,'想记住的事（选填）')}`;
}
function symptom(d,j) {
  return html`${group('哪里不舒服？',html`
      ${choices('name',unique(['头痛','咳嗽','鼻塞','发热','咽痛','胃痛','腹胀','头晕','疲劳','失眠','恶心','皮疹',...j.symptoms.slice(0,6).map(a=>a.name)]),d.name)}
      ${other('name',d,'也可以填写其他症状')}`)}
    ${group('不适程度',html`<div class="rating">${choices('severity',[1,2,3,4,5,6,7,8,9,10],d.severity)}</div>
      <div class="between muted"><span>轻微</span><span>非常严重</span></div>`)}
    ${pick(d,'duration','持续时间',['刚出现','不到 1 小时','半天','1 天','2–3 天','一周内','超过一周'])}
    ${pick(d,'part','部位（选填）',['头部','颈肩','胸部','腹部','腰背','四肢','全身'])}
    ${other('notes',d)}`;
}
function medicine(d,j) {
  const names = unique(j.meds.map(i=>i.name)).slice(0,10);
  return html`${group('药物或补剂名称',html`${names.length>0 && choices('name',names,d.name)}
      ${other('name',d,'按包装填写名称')}`)}
    ${pick(d,'category','类别',['处方药','非处方药','营养补剂','其他'])}
    ${group('实际用量与频次',html`${other('dose',d,'用量（选填）')}
      ${choices('frequency',['每日一次','每日两次','每日三次','每周一次','按需使用'],d.frequency)}
      ${other('frequency',d,'其他频次（选填）')}`)}
    ${segments('active',[[true,'在用'],[false,'已停用']],d.active)}
    ${note('这里只记录实际使用情况，剂量和频次请按处方或说明书核对。')}`;
}
function lab(l,i) {
  const key = 'labs.'+i+'.';
  return html`<div class="lab">
    ${section('指标 '+(i+1),action('removeLab','移除','danger',i))}
    ${choices(key+'name',['尿酸','空腹血糖','总胆固醇','甘油三酯','血红蛋白','白细胞计数','肌酐','低密度脂蛋白'],l.name)}
    ${field(key+'name',l.name,'指标名称')}
    <div class="pair">${field(key+'value',l.value,'结果原文') }${field(key+'unit',l.unit,'单位')}</div>
    ${choices(key+'unit',['mmol/L','μmol/L','mg/dL','g/L','U/L','%'],l.unit)}
    ${field(key+'ref',l.ref,'参考区间（选填）')}
    <h3>原单标记</h3>${choices(key+'flag',flags,l.flag)}
  </div>`;
}
function attachmentCard(file, i) {
  const title = file.name ? `${file.type} · ${file.name}` : `原件 ${i + 1}（${file.type}）`;
  return html`<div class="lab">
    <div class="between"><b>${title}</b>
      <div class="pair">
        ${action('preview', html`${icon('photo', 16)}查看`, 'soft', i)}
        ${action('removeFile', '移除', 'danger', i)}
      </div>
    </div>
    <div class="chips">${kinds.map(k => html`<button class="chip" data-cmd="fileLabel" data-arg="${i}:${k}"
      aria-pressed="${String((file.label || '') === k)}">${k}</button>`)}</div>
  </div>`;
}
function record(d,j,s,m) {
  const files = recordFiles(d);
  return html`${pick(d,'kind','就诊/主单据类型',kinds)}
    <div class="group">
      ${section('就诊原件（支持多文件归入同一档案）', html`<small>${files.length} / 8 份</small>`)}
      ${files.map(attachmentCard)}
      ${files.length < 8 && action('choose', html`${icon('plus',20)}${files.length ? '继续添加病历 / 检查单 / 处方' : '添加图片或 PDF（可多选）'}`, 'file wide')}
      ${note('一次就诊的门诊病历、检验单、影像报告与处方均可归入同一档案；单份上限 16 MB，本机加密保存。')}
    </div>
    ${files.length > 0 && html`<div class="group">
      ${m?.ocrRunning ? html`<div class="between"><b>${m.ocrProgress || '正在通过多模态 API 识别单据…'}</b>
          ${action('cancelOcr','取消','danger')}</div>
          ${note('长文档与多份单据将自动分批发送并合并提取结果；如单批失败将自动逐页重试，请保持页面打开。')}` :
        html`<div class="pair">
          ${action('ocrRecord', html`${icon('spark',18)}AI 自动识别并填充`, 'primary')}
          ${action('setupKey', '接口与密钥', 'soft')}
        </div>
        ${m?.ocrNotice && note(m.ocrNotice)}
        ${m?.ocrError && html`<p role="alert" class="issue">${m.ocrError}</p>`}
        ${!m?.ocrNotice && !m?.ocrError && note('自动识别本次就诊的全部原件页面（多页自动分批合并），回填日期、医院、诊断、处方与检验指标，回填后请人工核对。')}`}
    </div>`}
    <div class="group">
      <div class="between">
        <h3>离线文本解析（免 API 兜底）</h3>
        ${action('toggleOfflineOcr', (m?.showOfflineOcr || m?.ocrError) ? '收起' : '展开粘贴', 'link')}
      </div>
      ${(m?.showOfflineOcr || m?.ocrError) && html`<div class="fallback-box">
        ${note('如果 API 网络不可用或报错，可复制医院小程序/微信报告文字，或用 OPPO 小布识屏 / 相册提取文字后粘贴到下方，本机离线自动提取日期、医院、诊断、处方与检验指标。')}
        <textarea data-input="ocrPaste" rows="5" placeholder="粘贴病历、检查单或处方原文，例如：\n2026-04-10 北京协和医院 内分泌科\n临床诊断：高尿酸血症\n尿酸 486 ↑ μmol/L 208-428">${m?.ocrPasteText || ''}</textarea>
        ${action('offlineOcr', '本机离线解析并填充', 'primary wide')}
      </div>`}
    </div>
    ${pick(d,'department','科室（选填）',['体检中心','内科','外科','全科','口腔科','眼科','皮肤科','妇科','儿科'])}
    ${choices('hospital',unique(j.records.map(r=>r.hospital)).slice(0,5),d.hospital)}
    ${other('hospital',d,'医院或体检机构（选填）')}
    ${field('diagnosis',d.diagnosis,'核心诊断或体检结论（选填）','text',160)}
    ${field('notes',d.notes,'病历摘要、处方用药与医嘱（选填）','text',320)}
    ${d.labs.map(lab)}
    ${action('addLab',html`${icon('plus',18)}添加检验指标`,'soft wide')}`;
}
function metric(d,j,s,m) {
  const key = m.key;
  const [label,unit,,min,max,step,options] = metrics[key];
  return html`<div class="metric-options">${Object.keys(metrics).map(k=>html`
      <button data-cmd="metricKey" data-arg="${k}" aria-pressed="${String(k===key)}">
        ${d[k]!=null && icon('tick',13)}${metrics[k][0]}</button>`)}</div>
    ${group(label,numberPicker(key,d[key],label,unit,options,step,min,max))}
    ${Object.keys(metrics).filter(k=>d[k]!=null).map(k=>html`<div class="line">
      ${action('metricKey',metrics[k][0]+' · '+display(k,d[k]),'link',k)}
      ${action('unset','移除','danger',k)}</div>`)}
    ${note('按实际测量值选择，点上方项目可继续记录同一天的其他数据。')}`;
}
function profile(d,j,s) {
  const years = Array.from({length:121},(_,i)=>Number(s.today.slice(0,4))-i);
  return html`${pick(d,'goals','我想关注 · 可多选',['睡眠','运动习惯','体重变化','日常不适','用药管理','体检指标'],true)}
    ${field('name',d.name,'昵称（选填）','text',16)}
    <label class="between"><b>出生年份</b><select aria-label="出生年份" data-input="birth">
       <option value="">暂不填写</option>${years.map(year=>html`<option value="${year}" ${year===Number(d.birth)?'selected':''}>${year} 年</option>`)}
    </select></label>
    ${pick(d,'gender','性别',['女','男','未指定'])}
    ${pick(d,'blood','血型',['A','B','AB','O','未知'])}
    ${group('身高',numberPicker('height',d.height,'身高','cm',[150,155,160,165,170,175,180,185,190],1,30,270))}
    ${group('体重',numberPicker('weight',d.weight,'体重','kg',[45,50,55,60,65,70,75,80,85,90],0.1,1,500))}
    <div class="line">体质指数 BMI <b id="bmi">${bmi(d)||'待补充'}</b></div>
    ${custom(d,'allergies','过敏原',['青霉素','磺胺类','花生','牛奶','鸡蛋','海鲜','花粉','尘螨'])}
    ${custom(d,'history','既往史',['高血压','糖尿病','哮喘','偏头痛','高血脂','过敏性鼻炎'])}
    ${custom(d,'family','家族史',['高血压','糖尿病','冠心病','脑卒中','高血脂'])}
    ${pick(d,'sleep','日常作息',['规律','早睡早起','偶尔熬夜','经常熬夜','轮班'])}
    ${pick(d,'exercise','每周运动',['很少','1–2 次','3–4 次','5 次以上'])}
    ${pick(d,'diet','饮食偏好',['均衡','素食','清淡','偏甜','偏咸','常点外卖'],true)}`;
}
const titles = {labs:'检验趋势',privacy:'隐私与存储',history:'全部记录',import:'导入健康数据',meds:'用药与补剂',
  reports:'摘要与分析',ai:'AI 健康分析',notices:'许可与致谢'};
const editors = {check,symptom,med:medicine,record,metric,profile};
function history(j,m) {
  const entries = [
    ...Object.values(j.checkins).map(i=>[i,ribbon(i.mood,'smile',i.date,'pastCheck',i.date)]),
    ...j.symptoms.map(i=>[i,symptomRow(i)]), ...j.meds.map(i=>[i,medRow(i)]),
    ...j.records.map(i=>[i,recordRow(i)]),
    ...Object.values(j.days).map(i=>[i,ribbon(i.date,'watch',metricSummary(i),'day',i.date)])
  ].sort(([a],[b])=>byDate(a,b));
  return html`${entries.length ? entries.slice(0,m.limit).map(([,row])=>row) : note('从今天开始，记下第一条状态吧。')}
    ${entries.length>m.limit && action('more','显示更多','soft wide')}`;
}
function info(j,s,m) {
  switch (m.kind) {
    case 'ai': return analysisSheet(j,s,m);
    case 'notices': return html`<p class="plain">${m.notices || '正在读取…'}</p>`;
    case 'history': return history(j,m);
    case 'meds': return html`${action('med','添加用药或补剂','soft wide')}${j.meds.map(medRow)}`;
    case 'reports': return html`${action('report','生成近期就诊摘要','soft wide')}
      ${j.reports.map(r=>ribbon((r.offline?'离线分析 · ':r.analysis?'AI 分析 · ':'就诊摘要 · ')+'近 '+r.count+' 天',r.analysis?'spark':'paper',r.start+' 至 '+r.date,'report',r.id))}`;
    case 'report': return html`<b>${m.item.start} 至 ${m.item.date}</b>
      ${note(m.item.offline?'由本机离线规则引擎整理，未上传任何数据。仅供了解趋势与就医沟通，不能替代专业医疗诊断。':m.item.analysis?'AI 可能出错，仅供了解趋势。请与专业医务人员核实，勿据此调整用药。':'根据本机已保存的记录整理，空白项表示没有对应记录。仅供就诊沟通，不能替代诊断。')}
      ${m.item.sections.map(([title,lines])=>group(title,lines.length ? lines.map(text=>html`<p class="plain">${text}</p>`) : note('未记录')))}`;
    case 'labs': {
      const groups = labHistory(j.records);
      if (!groups.length) return note('需要至少两条同名同单位的数值记录。');
      const group = groups[m.lab || 0] || groups[0];
      return html`<div class="chips">${groups.map((g,i)=>html`<button data-cmd="lab" data-arg="${i}"
        class="chip" aria-pressed="${String(g===group)}">${g.name} · ${g.unit}</button>`)}</div>
        ${note('按检查顺序排列，每个点代表一次检验。只对比同名同单位的数字结果。')}
        ${plot(group.points)}
        ${[...group.points].reverse().map(p=>ribbon(p.text+' '+group.unit,'paper',
          p.date+' · '+p.flag,'record',p.id))}`;
    }
    case 'privacy': return html`
      ${group('本机加密保存',html`<p>档案和病历原件默认保存在这台手机，不自动同步。卸载或清除数据会丢失记录。已保存的摘要和分析是独立副本，需要单独删除。</p>`)}
      ${group('联网由你决定',html`<p>开启接收后可通过可信 Wi-Fi 导入 Apple 健康 ZIP，关闭页面即停止接收。扫码页通过 HTTP 打开，存在被篡改的风险。</p>
        <p>AI 分析仅在你确认后将预览摘要和分析指令交给 OpenAI。按 API 用量计费，服务方可能保留安全日志。密钥默认只在本次运行有效，可选加密记住。</p>`)}
      ${group('由你选择文件',html`<p>应用只读取你选中的文件。导出的 CSV 模板只有列名，不包含个人数据。</p>`)}
      ${group('使用范围',html`<p>本应用仅整理记录，不能诊断疾病或指导用药。请按原单选择检验标记，有疑问请咨询专业医务人员。</p>`)}
      ${action('notices','许可与致谢','soft wide')}`;
    case 'import': return m.rows ? html`
      ${m.appleRows && appleRange(m)}
      <h2>将导入 ${m.rows.length} 天数据</h2>
      <span>${m.rows[0].date} 至 ${m.rows[m.rows.length-1].date}</span>
      ${note('已有 '+m.rows.filter(r=>j.days[r.date]).length+' 天记录。同日同项将覆盖，其他项保留。'+(m.appleRows?'如有睡眠记录，总时长和分期将一起替换。':''))}
      ${m.rows.slice(-m.limit).reverse().map(r=>html`<div class="sample"><b>${r.date}</b><p>${metricSummary(r)}</p></div>`)}
      ${m.rows.length>m.limit && action('more','显示更多','soft wide')}` : html`
      ${applePanel(m)}
      ${!m.waiting && m.progress==null && !m.error && html`<h3>其他穿戴设备</h3>
      ${note('选择手环导出的 CSV 或 JSON，每行或每个对象对应一天。文件上限 4 MB，使用 UTF-8 编码。')}
      ${action('choose',html`${icon('records')}选择本机文件`,'soft wide')}
      ${action('template','保存空白 CSV 模板','soft wide')}
      ${group('导入规则',note('支持日期、步数、睡眠、心率、HRV、血氧等。无效项会跳过。文件内同日步数、运动时长和热量会相加，其他字段保留最后一次有效值。保存前请核对预览。'))}`}`;
  }
}
export function renderSheet(j,s,m) {
  const {kind,item,existing,confirm} = m;
  const title = item?.analysis ? 'AI 健康分析' : typeLabels[kind] || titles[kind];
  const editor = editors[kind];
  const showDate = editor && kind!=='profile';
  const save = editor || (kind==='import' && m.rows) || (kind==='report' && !existing);
  return html`<div class="shade" data-cmd="close"></div>
    <section class="sheet" role="dialog" aria-modal="true" aria-label="${title}">
      <div class="sheet-head"><h2>${title}</h2>
        <button data-cmd="close" aria-label="关闭" class="close">${icon('close',21)}</button></div>
      <div class="sheet-body">
        ${confirm ? html`<p>${confirm==='delete'?'删除这条记录和关联原件后无法恢复。':'关闭后会丢失尚未保存的修改。'}</p>` : html`
        ${showDate && html`<div class="between"><b>${kind==='med'?'开始日期':'记录日期'}</b>
          ${existing && ['metric','check'].includes(kind) ? item.date : dayPicker('date',item.date,s.today)}</div>`}
        ${editor ? editor(item,j,s,m) : info(j,s,m)}`}
      </div>
      ${confirm ? html`<footer>${action('resume','返回','soft') }${action('confirm',confirm==='delete'?'确认删除':'放弃修改','remove')}</footer>`
        : (existing || save) && html`<footer>
          ${existing && action('delete',html`${icon('trash',18)}删除`,'danger')}
          ${save && action('save',kind==='import'?'确认导入':item?.analysis?'保存分析':kind==='report'?'保存摘要':'保存','primary')}
        </footer>`}
    </section>`;
}
