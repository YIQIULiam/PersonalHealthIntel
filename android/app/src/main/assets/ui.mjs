class Markup {
  constructor(source) { this.source = source; }
  toString() { return this.source; }
}
function escape(value) {
  if (value instanceof Markup) return value.source;
  if (Array.isArray(value)) return value.map(escape).join('');
  if (value === false || value == null) return '';
  return String(value).replace(/[&<>"']/g, c =>
    ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
}
// Use only for static template literals. Dynamic strings, including imported data, are text.
export function html(strings, ...args) {
  return new Markup(strings.reduce((out, str, i) => out + escape(args[i-1]) + str, ''));
}
const paths = {
  qr:'M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h3v3h-3z M21 14v4h-1 M14 21h3 M21 21h-.1',
  today:'M4 4h6v7H4z M14 4h6v4h-6z M14 12h6v8h-6z M4 15h6v5H4z',
  trend:'M3 19V5 M3 19h18 M6 14l5-5 4 3 6-8 M16 4h5v5',
  records:'M3 7V5a2 2 0 0 1 2-2h5l3 3h6a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z M3 9h18 M9 14.5h6 M12 11.5v6',
  profile:'M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0 M4 21v-1a6 6 0 0 1 6-6h4a6 6 0 0 1 6 6v1',
  lock:'M7 10V7a5 5 0 0 1 10 0v3M6 10h12a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2M12 14v3',
  safe:'M12 2 4 5v6c0 6 5 9 8 11 3-2 8-5 8-11V5L12 2z M8.5 11.5l2.5 2.5 4.5-5',
  med:'M4 12 12 4a5.66 5.66 0 0 1 8 8l-8 8a5.66 5.66 0 0 1-8-8z M8 8l8 8 M15.5 6.5q2 0 2 2',
  symptom:'M12 21c-2.2-2-9.5-6.6-9.5-12.3A5.4 5.4 0 0 1 12 5.2a5.4 5.4 0 0 1 9.5 3.5C21.5 14.4 14.2 19 12 21z M3.7 12H8l2-3.5 3 7 2.2-4H20',
  pulse:'M2 12h5l3-9 4.5 18L18 12h4',
  heart:'M12 21c-2.2-2-9.5-6.6-9.5-12.3A5.4 5.4 0 0 1 12 5.2a5.4 5.4 0 0 1 9.5 3.5C21.5 14.4 14.2 19 12 21z',
  drop:'M12 2C10 6 4.5 10.5 4.5 14A7.5 7.5 0 0 0 19.5 14C19.5 10.5 14 6 12 2zM8 14q0 3 3 4',
  walk:'M17 4a1.6 1.6 0 1 1-3.2 0A1.6 1.6 0 0 1 17 4M5 11l2-3 5-1 4 5 4 .5M12 7l-2 6 5 3 1 5M10 13l-2 5-5 3',
  moon:'M20.5 14.2A9 9 0 1 1 9.8 3.5 8.6 8.6 0 0 0 20.5 14.2M17 3v6M14 6h6',
  fire:'M12 2c1 7 7 6 7 13a7 7 0 1 1-14 0c0-4 3-7 3-7l.5 4Q12 9 12 2z',
  watch:'M7 7l1-4h8l1 4 M7 17l1 4h8l1-4 M9 6h6a4 4 0 0 1 4 4v4a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4v-4a4 4 0 0 1 4-4z M8 12h2l1-2 2 4 1-2h2',
  paper:'M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9zM14 3v6h6M8 12h8M8 16h5',
  record:'M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9zM14 3v6h6M9 14h6M12 11v6',
  plus:'M4 12h16 M12 4v16',minus:'M4 12h16',close:'M6 6l12 12M6 18 18 6',
  right:'M9 6l6 6-6 6', next:'M5 12h14 M13 6l6 6-6 6', diagonal:'M5 19 19 5M7 5h12v12',
  tick:'M4 12l5 5L20 6',download:'M12 3v12M7 10l5 5 5-5M4 16v5h16v-5',
  calendar:'M6 5h12q3 0 3 3v10q0 3-3 3H6q-3 0-3-3V8q0-3 3-3zM8 3v4M16 3v4M3 10h18M8 15h2M14 15h2',
  spark:'M10 3q0 9 8 9-8 0-8 9 0-9-8-9 8 0 8-9z M19 2v6M16 5h6',
  smile:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M8.5 9v1M15.5 9v1M8 14q4 5 8 0',
  trash:'M4 6h16M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7M14 10v7',
  photo:'M4 5h16v14H4z M4 16l5-5 4 4 2-2 5 5 M16 8v1',
  search:'M17 10a7 7 0 1 1-14 0 7 7 0 0 1 14 0M15 15l6 6'
};
export const icon = (name, size=22) => html`<svg class="icon" width="${size}" height="${size}" viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[name]}"/></svg>`;
export const action = (cmd,label,cls='',arg='') => html`<button class="${cls}" data-cmd="${cmd}" data-arg="${arg}">${label}</button>`;
export const section = (title,right) => html`<div class="section"><h2>${title}</h2>${right}</div>`;
export const ribbon = (name,iconName,detail,cmd,arg='',suffix='') => html`
  <button class="row" data-cmd="${cmd}" data-arg="${arg}">
    <span class="tile ${iconName}">${icon(iconName)}</span>
    <span class="grow"><b>${name}</b>${detail && html`<small>${detail}</small>`}</span>
    ${suffix}${icon('right',17)}
  </button>`;
export const link = (cmd,label,arg='') => action(cmd,html`${label}${icon('right',15)}`,'link',arg);

export function choices(key,values,current,multi=false) {
  return html`<div class="chips">${values.map(option => {
    const [value,label] = Array.isArray(option) ? option : [option,option];
    const active = multi ? (current || []).includes(value) : current === value;
    return html`<button class="chip" data-cmd="${multi?'toggle':'select'}" data-field="${key}"
      data-arg="${value}" aria-pressed="${String(active)}">${active && icon('tick',15)}${label}</button>`;
  })}</div>`;
}
export function segments(cmd,options,active) {
  return html`<div class="segments">${options.map(([key,label])=>html`
    <button data-cmd="${cmd}" data-arg="${String(key)}" aria-pressed="${String(key===active)}">${label}</button>`)}</div>`;
}
export function field(key,value,hint,attrs='text',max=90) {
  return html`<input aria-label="${hint}" placeholder="${hint}" type="${attrs}" data-input="${key}"
    maxlength="${max}" autocomplete="off" value="${value ?? ''}">`;
}
export const dayPicker = (key,date,max) => html`<label class="date">${icon('calendar',19)}
  <input aria-label="记录日期" type="date" data-input="${key}" value="${date}" max="${max}" min="1900-01-01"></label>`;
export function numberPicker(key, value, label, unit, options, step, min, max) {
  const adjust = (name,sign) => html`<button data-cmd="step" data-field="${key}" data-arg="${sign*step}"
    data-min="${min}" data-max="${max}" aria-label="${sign > 0 ? '增加':'减少'}${label}">${icon(name,18)}</button>`;
  return html`<div class="numbers"><div class="stepper">${adjust('minus',-1)}
    <input type="number" inputmode="decimal" aria-label="${label}" min="${min}" max="${max}"
      data-input="${key}" step="any" placeholder="点选或填写" value="${value??''}"><span>${unit}</span>
    ${adjust('plus',1)}</div>
    ${choices(key,options.map(n=>[n, key === 'sleepTotalMins' ? (n/60)+' h' : n]),value)}
  </div>`;
}
