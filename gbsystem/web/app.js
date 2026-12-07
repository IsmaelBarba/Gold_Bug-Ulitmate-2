// Generic renderer: every module sends {title, status, summary, blocks[]} and
// this file draws it. New modules or new layouts need no changes here.
const grid = document.getElementById('grid');
let lastAlertTime = 0, nextDecision = null;

const esc = v => String(v ?? '').replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const fmtTime = t => new Date(t * 1000).toLocaleTimeString([], {hour:'2-digit', minute:'2-digit'});

function toast(msg) {
  const d = document.createElement('div'); d.textContent = msg;
  document.getElementById('toast').append(d); setTimeout(() => d.remove(), 5000);
}

function beep() {
  if (!document.getElementById('sound').checked) return;
  const a = new AudioContext(), o = a.createOscillator(); o.frequency.value = 880;
  o.connect(a.destination); o.start(); setTimeout(() => { o.stop(); a.close(); }, 180);
}

async function act(module, action, payload, confirmText) {
  if (confirmText && !window.confirm(confirmText)) return;
  const r = await fetch('/api/action', {method:'POST', headers:{'Content-Type':'application/json'},
                                         body: JSON.stringify({module, action, payload})});
  const res = await r.json(); toast(res.message || (res.ok ? 'Done' : 'Failed')); refresh();
}

const renderers = {
  kv: b => `<dl class="kv">${b.items.map(([k, v, t]) => `<dt>${esc(k)}</dt><dd class="t-${esc(t||'')}">${esc(v)}</dd>`).join('')}</dl>`,
  list: b => b.items.length ? `<ul class="list">${b.items.map(i =>
      `<li class="t-${esc(i.tone||'')}">${i.time ? `<time>${fmtTime(i.time)}</time>` : ''}${esc(i.text)}</li>`).join('')}</ul>`
      : (b.empty ? `<div class="empty">${esc(b.empty)}</div>` : ''),
  table: b => b.rows.length ? `<table><thead><tr>${b.columns.map(c => `<th>${esc(c)}</th>`).join('')}${
      b.rows.some(r => r.actions && r.actions.length) ? '<th></th>' : ''}</tr></thead><tbody>${
      b.rows.map(r => `<tr class="${esc(r.tone||'')}">${r.cells.map(c => `<td title="${esc(c)}">${esc(c)}</td>`).join('')}${
        r.actions ? `<td>${r.actions.map(a => `<button data-act='${esc(JSON.stringify(a))}'>${esc(a.label)}</button>`).join(' ')}</td>` : ''}</tr>`).join('')}</tbody></table>`
      : `<div class="empty">${esc(b.empty)}</div>`,
  pre: b => `<div class="pre"><small>${esc(b.label || '')}</small><pre>${esc(b.text)}</pre></div>`,
  countdown: b => { nextDecision = b.target; return `<div class="countdown" data-countdown>--:--<small>${esc(b.label)}</small></div>`; },
  form: (b, key) => `<form class="f" data-module="${esc(key)}" data-action="${esc(b.action)}">${b.fields.map(f =>
      `<label>${esc(f.label)}${f.type === 'select'
        ? `<select name="${esc(f.name)}">${(f.options||[]).map(o => `<option>${esc(o)}</option>`).join('')}</select>`
        : `<input name="${esc(f.name)}" type="${f.type === 'number' ? 'number' : 'text'}" step="any">`}</label>`).join('')}
      <button type="submit">${esc(b.submit)}</button></form>`,
};

function panelHTML(p, width) {
  const blocks = (p.blocks || []).map(b => (renderers[b.kind] || (() => ''))(b, p.key)).join('');
  return `<section class="panel s-${esc(p.status)}" style="grid-column:span ${width}" data-key="${esc(p.key)}">
    <div class="head"><span class="dot"></span><h2>${esc(p.title)}</h2><span class="sum" title="${esc(p.summary)}">${esc(p.summary)}</span></div>
    <div class="body">${blocks}</div></section>`;
}

function render(state) {
  const focused = document.activeElement && document.activeElement.closest('form');
  document.getElementById('meta').textContent =
    `${state.source}${state.profile ? ' · ' + state.profile : ''} · updated ${fmtTime(state.time)}`;
  document.getElementById('problems').innerHTML = (state.problems || []).map(p => `<div class="problem">${esc(p)}</div>`).join('');
  const layout = state.layout && state.layout.length ? state.layout : Object.keys(state.panels).map(k => [k, 1]);
  for (const [key, width] of layout) {
    const p = state.panels[key]; if (!p) continue;
    let el = grid.querySelector(`[data-key="${key}"]`);
    if (el && focused && el.contains(focused)) continue;   // don't wipe a form you are typing in
    const html = panelHTML(p, width);
    if (!el) { grid.insertAdjacentHTML('beforeend', html); continue; }
    const saved = [...el.querySelectorAll('select, input')].map(f => [f.name, f.value]);
    const tmp = document.createElement('div'); tmp.innerHTML = html;
    const fresh = tmp.firstElementChild;
    for (const [name, value] of saved) {           // keep what you picked or typed
      const f = fresh.querySelector(`[name="${name}"]`);
      if (f && value && (f.tagName !== 'SELECT' || [...f.options].some(o => o.value === value))) f.value = value;
    }
    el.replaceWith(fresh);
  }
  const newest = (state.alerts || [])[0];
  if (newest && newest.time > lastAlertTime) {
    if (lastAlertTime) { toast(newest.text); beep(); }
    lastAlertTime = newest.time;
  }
}

grid.addEventListener('click', e => {
  const b = e.target.closest('button[data-act]'); if (!b) return;
  const a = JSON.parse(b.dataset.act);
  act(a.module, a.action, a.payload, a.confirm);
});
grid.addEventListener('submit', e => {
  e.preventDefault(); const f = e.target;
  act(f.dataset.module, f.dataset.action, Object.fromEntries(new FormData(f)));
  if (f.dataset.module !== 'tools') f.reset();
});

setInterval(() => {
  const el = document.querySelector('[data-countdown]'); if (!el || !nextDecision) return;
  let s = Math.max(0, Math.round(nextDecision - Date.now() / 1000));
  el.firstChild.textContent = `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}, 250);

async function refresh() {
  try { render(await (await fetch('/api/state')).json()); }
  catch (e) { document.getElementById('meta').textContent = 'Engine not reachable'; }
}
refresh(); setInterval(refresh, 2000);
