import { createStore, shared, entry } from './store.js';
import { assigneesOf, dateKey, parseKey, weekStart, monthStart, addMonths, todayItems, upcoming, dayItems, weekCounts, cleanCode, showCode } from './logic.js';

const $ = s => document.querySelector(s);
const root = $('#app'), sheet = $('#sheet'), toastEl = $('#toast');
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const DAYS = ['日', '一', '二', '三', '四', '五', '六'];
const WEEK = [1, 2, 3, 4, 5, 6, 0];
const COLORS = ['#c2412d', '#2563a8', '#2e7d4f', '#8a4fa3', '#b0670a', '#0f7a80', '#b83a72', '#5b6670'];
// COLORS 是存在資料庫的值，不能改；畫面上顯示對應的柔和色
const SOFT = ['#ad5a48', '#55769a', '#5c7d52', '#836695', '#97692c', '#47797a', '#a95c78', '#74695d'];
const soft = c => SOFT[COLORS.indexOf(c)] || SOFT[7];
const PRESETS = [
  ['洗碗', 'daily'], ['倒垃圾', 'daily'], ['煮晚餐', 'daily'], ['擦餐桌', 'daily'],
  ['洗衣服', 'weekly', [3, 6]], ['晾衣服、摺衣服', 'weekly', [3, 6]], ['吸地拖地', 'weekly', [6]],
  ['刷浴室', 'weekly', [0]], ['澆花', 'weekly', [1, 4]], ['採買', 'weekly', [6]],
];

// 試用與共用模式分開記，避免拿試用的代碼去連雲端
const SESSION = shared ? 'chores.session.cloud' : 'chores.session';
const saved = JSON.parse(localStorage.getItem(SESSION) || '{}');
const S = { code: saved.code || null, me: saved.me || null, tab: 'today', data: null, month: monthStart(), sel: dateKey() };
let store, unsub, joinCode = cleanCode(location.hash.startsWith('#join=') ? location.hash : '');

const persist = () => localStorage.setItem(SESSION, JSON.stringify({ code: S.code, me: S.me }));
let toastTimer;
function toast(msg) {
  toastEl.textContent = msg; toastEl.classList.add('on');
  clearTimeout(toastTimer); toastTimer = setTimeout(() => toastEl.classList.remove('on'), 3200);
}
const fail = e => { console.error(e); toast(navigator.onLine ? '沒有存成功，請再試一次' : '目前離線，連線後再試一次'); };
// 離線時寫入會先排隊，不等伺服器回應
const write = p => { p.catch(fail); };

function enter(code) {
  S.code = code; S.data = null; persist(); unsub?.();
  unsub = store.subscribe(code, d => { S.data = d; render(); }, fail);
  render();
}

/* ---------- 畫面 ---------- */
const magnet = (m, cls = '') => m
  ? `<span class="magnet ${cls}" style="--c:${soft(m.color)}" aria-hidden="true">${esc([...m.name][0])}</span>`
  : `<span class="magnet empty ${cls}" aria-hidden="true"></span>`;
// 一群人：頭像疊在一起，名字用頓號連起來
const known = ids => ids.map(id => S.data.members[id]).filter(Boolean);
const magnets = ids => {
  const ms = known(ids);
  if (ms.length < 2) return magnet(ms[0]);
  return `<span class="stack" aria-hidden="true">${ms.slice(0, ms.length > 3 ? 2 : 3).map(m => magnet(m)).join('')}${ms.length > 3 ? `<span class="magnet more">+${ms.length - 2}</span>` : ''}</span>`;
};
const names = ids => known(ids).map(m => esc(m.name)).join('、');
const paint = ids => { const c = known(ids).map(m => soft(m.color)), n = c.length; return n < 2 ? c[0] : `linear-gradient(90deg,${c.map((x, i) => `${x} ${i / n * 100}% ${(i + 1) / n * 100}%`).join()})`; };
const btn = (act, label, id = '', cls = '') => `<button class="btn ${cls}" data-act="${act}" data-id="${esc(id)}">${label}</button>`;
const repeatText = c => c.repeat === 'daily' ? '每天'
  : c.repeat === 'weekly' ? '每週' + WEEK.filter(d => c.days?.includes(d)).map(d => DAYS[d]).join('、')
  : c.repeat === 'monthly' ? `每月 ${c.monthDay} 日`
  : `${parseKey(c.date).getMonth() + 1}/${parseKey(c.date).getDate()} 一次`;

function render() {
  const a = document.activeElement, key = a?.dataset?.act && root.contains(a) ? [a.dataset.act, a.dataset.id] : null;
  if (!S.code) root.innerHTML = welcome();
  else if (!S.data?.ready) root.innerHTML = `<p class="loading">載入中…</p>`;
  else if (!S.data.members[S.me]) root.innerHTML = whoAmI();
  else root.innerHTML = main();
  if (key) [...root.querySelectorAll('[data-act]')].find(e => e.dataset.act === key[0] && e.dataset.id === key[1])?.focus({ preventScroll: true });
}

const welcome = () => `<main class="solo">
  <img src="icons/dog-192.png" width="96" height="96" alt="" class="logo">
  <h1>歐拉做家事</h1>
  <p>看看今天還有什麼家事，各自認領。</p>
  ${shared ? '' : `<p class="note">目前是試用模式，資料只存在這台裝置。</p>`}
  <form data-form="create"><label>家庭名稱<input name="name" required maxlength="20" placeholder="例如：陳家"></label>
    <button class="btn primary">建立家庭看板</button></form>
  <form data-form="join"><label>家人給你的家庭代碼或連結<input name="code" required autocomplete="off" autocapitalize="characters" value="${joinCode ? showCode(joinCode) : ''}" placeholder="XXXX-XXXX-XXXX"></label>
    <button class="btn">加入家庭</button></form>
</main>`;

const whoAmI = () => {
  const ms = Object.values(S.data.members);
  return `<main class="solo"><h1>${esc(S.data.family.name)}</h1>
  <p>${ms.length ? '你是哪一位？' : '先把自己加進來。'}</p>
  <div class="people">${ms.map(m => `<button class="person" data-act="iam" data-id="${esc(m.id)}">${magnet(m, 'big')}<span>${esc(m.name)}</span></button>`).join('')}</div>
  ${btn('newMe', ms.length ? '我不在名單上' : '新增我自己', '', ms.length ? '' : 'primary')}
  ${btn('leave', '換一個家庭', '', 'quiet')}</main>`;
};

const MOON = `<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linejoin="round" aria-hidden="true"><path d="M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.5z"/></svg>`;
const md = k => `${parseKey(k).getMonth() + 1}/${parseKey(k).getDate()}`;
const GEAR = `<svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3.2"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-2.8 1.17V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-2.9-1.18l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 3.1 14H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.18-2.9l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 10 3.1V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 2.9 1.18l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 20.9 10H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>`;

function main() {
  const { family, members, chores, entries } = S.data, now = new Date();
  const items = todayItems(chores, entries, members, dateKey(now));
  const active = items.filter(i => !i.snoozed), left = active.filter(i => !i.done).length;
  const line = !items.length ? '今天沒有排家事' : left ? `今天還剩 <b>${left}</b> 件` : active.length ? '今天的家事都做完了' : '今天先休息';
  const tabs = [['today', '今天'], ['calendar', '日曆'], ['family', '家人']];
  return `<header><div><p class="sub">${esc(family.name)}・${now.getMonth() + 1}月${now.getDate()}日 星期${DAYS[now.getDay()]}</p>
    <h1>${line}</h1></div>
    <div class="tools">${S.tab === 'today' ? `<button class="gear" data-act="tab" data-id="chores" aria-label="管理家事清單">${GEAR}</button>` : ''}
    <button class="me" data-act="switchMe" data-id="" aria-label="目前是${esc(members[S.me].name)}，切換身分">${magnet(members[S.me], 'big')}</button></div></header>
  ${active.length ? `<div class="bar" aria-hidden="true">${active.map(i => `<i class="${i.done ? 'd' : i.assignees.length ? 'c' : ''}"></i>`).join('')}</div>` : ''}
  ${shared ? '' : `<p class="note">試用模式：資料只在這台裝置，家人還看不到。</p>`}
  <main>${S.tab === 'today' ? today(items) : S.tab === 'calendar' ? calendar() : S.tab === 'chores' ? choreList() : familyTab()}</main>
  <nav>${tabs.map(([k, t]) => `<button data-act="tab" data-id="${k}" ${(S.tab === 'chores' ? 'today' : S.tab) === k ? 'aria-current="page"' : ''}>${t}</button>`).join('')}</nav>`;
}

function today(items) {
  if (!Object.keys(S.data.chores).length) return `<section class="blank"><h2>還沒有家事</h2><p>先從常見的家事挑幾樣，或自己新增。</p>
    <div class="row">${btn('presets', '挑選常見家事', '', 'primary')}${btn('editChore', '自己新增')}</div></section>`;
  const { members } = S.data;
  const card = i => {
    const id = i.eid, ids = i.done ? i.doneBys : i.assignees, who = names(ids), mine = i.assignees.includes(S.me);
    const meta = [i.overdue ? `<span class="late">晚了 ${i.overdue} 天</span>` : '', i.early ? `提前做，原定 ${md(i.occ)}` : '',
      who ? who + (i.done ? '完成' : '') : i.done ? '已完成' : ''].filter(Boolean).join('・');
    const acts = i.done ? btn('undo', '復原', id, 'quiet')
      : i.snoozed ? btn('unsnooze', '還是要做', id)
      : i.early ? btn('unearly', '不提前', id, 'quiet') + btn('done', '完成', id, mine ? 'primary' : '')
      : `<button class="btn quiet moon" data-act="snooze" data-id="${esc(id)}" aria-label="今天不做「${esc(i.chore.title)}」">${MOON}</button>` + (
        !i.assignees.length ? btn('assign', '指派', id) + btn('claim', '我來做', id, 'primary')
        : btn('assign', '換人', id, 'quiet') + btn('done', '完成', id, mine ? 'primary' : ''));
    return `<li class="card ${i.done ? 'done' : ''}">${magnets(ids)}<div class="t"><strong>${esc(i.chore.title)}</strong>${meta ? `<small>${meta}</small>` : ''}${i.overdue ? `<button class="skip" data-act="skip" data-id="${esc(id)}">跳過這次</button>` : ''}</div><div class="acts">${acts}</div></li>`;
  };
  const col = (title, list, empty, extra = '') => `<section class="col"><h2>${title}<span>${list.length}</span></h2>
    ${list.length ? `<ul>${list.map(card).join('')}</ul>` : `<p class="empty-col">${empty}</p>`}${extra}</section>`;
  const open = items.filter(i => !i.done && !i.snoozed), snoozed = items.filter(i => i.snoozed), claimed = open.filter(i => i.assignees.length);
  claimed.sort((a, b) => b.assignees.includes(S.me) - a.assignees.includes(S.me));
  return `<div class="board">${col('還沒人做', open.filter(i => !i.assignees.length), claimed.length ? '都有人認領了' : '沒有要做的家事', upcoming(S.data.chores, S.data.entries, members, dateKey()).length ? `<div class="row">${btn('early', '提前做之後的家事')}</div>` : '')}
    ${col('已認領', claimed, '還沒有人認領')}
    ${col('做完了', items.filter(i => i.done), '完成的家事會出現在這裡')}
    ${snoozed.length ? col('今天不做', snoozed, '') : ''}</div>`;
}

function calendar() {
  const { members, chores, entries } = S.data, today = dateKey();
  const first = parseKey(S.month), y = first.getFullYear(), m = first.getMonth();
  const itemsOn = k => dayItems(chores, entries, members, k, today);
  const cells = Array.from({ length: new Date(y, m + 1, 0).getDate() }, (_, i) => {
    const k = dateKey(new Date(y, m, i + 1)), items = itemsOn(k);
    const dots = items.filter(x => x.chore.repeat !== 'daily'); // 每天的家事天天都有，不畫點
    return `<button class="day${k === today ? ' now' : ''}" data-act="pickDay" data-id="${k}" aria-pressed="${k === S.sel}" ${k === today ? 'aria-current="date"' : ''}
      aria-label="${m + 1}月${i + 1}日，${items.length} 件家事" ${i ? '' : `style="grid-column:${(first.getDay() + 6) % 7 + 1}"`}><b>${i + 1}</b>
      <span class="dots">${dots.slice(0, 4).map(x => { const c = paint(x.done ? x.doneBys : x.assignees); return `<i ${c ? `style="--c:${c}"` : 'class="open"'}></i>`; }).join('')}</span></button>`;
  }).join('');
  const d = parseKey(S.sel), list = itemsOn(S.sel), past = S.sel < today;
  return `<div class="cal"><section><div class="cal-head"><button class="btn quiet" data-act="month" data-id="-1" aria-label="上個月" ${S.month <= addMonths(monthStart(), -2) ? 'disabled' : ''}>‹</button>
    <h2 aria-live="polite">${y}年${m + 1}月</h2><button class="btn quiet" data-act="month" data-id="1" aria-label="下個月">›</button></div>
    <div class="grid">${WEEK.map(w => `<span class="dow" aria-hidden="true">${DAYS[w]}</span>`).join('')}${cells}</div>
    <p class="hint">圓點是每天以外的家事，顏色代表負責的人，空心是還沒人認領。</p></section>
  <section><h2 class="h">${d.getMonth() + 1}月${d.getDate()}日 星期${DAYS[d.getDay()]}${S.sel === today ? '（今天）' : ''}</h2>
    ${list.length ? `<ul class="list">${list.map(i => {
      const ids = i.done ? i.doneBys : i.assignees, who = names(ids);
      const meta = [i.overdue ? `<span class="late">晚了 ${i.overdue} 天</span>` : '', i.snoozed ? '今天不做' : '', i.early ? `提前做，原定 ${md(i.occ)}` : '', i.done ? (who || '已') + '完成' : who || '開放認領'].filter(Boolean).join('・');
      return `<li class="card ${i.done ? 'done' : ''}">${magnets(ids)}<div class="t"><strong>${esc(i.chore.title)}</strong><small>${meta}</small></div></li>`;
    }).join('')}</ul>` : `<p class="empty-col">${past ? '這天沒有完成的家事' : '這天沒有排家事'}</p>`}</section></div>`;
}

function choreList() {
  const { members, entries } = S.data;
  const list = Object.values(S.data.chores).filter(c => !(c.repeat === 'once' && (entries[c.id]?.done || entries[c.id]?.skipped)))
    .sort((a, b) => (a.createdAt || 0) - (b.createdAt || 0));
  return `<div class="cal-head"><h2>家事清單</h2>${btn('tab', '回到今天', 'today', 'quiet')}</div>
  <div class="row">${btn('editChore', '新增家事', '', 'primary')}${btn('presets', '挑選常見家事')}</div>
  <ul class="list">${list.map(c => `<li><button class="line" data-act="editChore" data-id="${esc(c.id)}">${magnets(assigneesOf(c))}
    <span class="t"><strong>${esc(c.title)}</strong><small>${repeatText(c)}・${names(assigneesOf(c)) ? `固定由${names(assigneesOf(c))}做` : '開放認領'}</small></span><span class="edit">編輯</span></button></li>`).join('')}</ul>`;
}

function familyTab() {
  const { members, entries } = S.data, n = weekCounts(entries, weekStart()), max = Math.max(1, ...Object.values(n));
  return `<section><h2 class="h">這週完成</h2><ul class="list">${Object.values(members).sort((a, b) => (n[b.id] || 0) - (n[a.id] || 0)).map(m => `<li>
    <button class="line" data-act="editMember" data-id="${esc(m.id)}">${magnet(m)}<span class="t"><strong>${esc(m.name)}${m.id === S.me ? '（我）' : ''}</strong>
    <span class="meter"><i style="width:${(n[m.id] || 0) / max * 100}%"></i></span></span><span class="n">${n[m.id] || 0} 件</span></button></li>`).join('')}</ul>
    <div class="row">${btn('editMember', '新增家人')}</div></section>
  <section><h2 class="h">邀請家人</h2><p class="code">${showCode(S.code)}</p>
    <p class="hint">${shared ? '請家人先打開這個網站、加入主畫面，再從主畫面打開並輸入代碼。知道代碼的人都能查看和修改，只傳給家人就好。' : '試用模式下，家人的裝置無法用這個代碼加入。完成 Firebase 設定後才能共用。'}</p>
    <div class="row">${shared ? btn('invite', '傳送邀請', '', 'primary') : ''}${btn('leave', '離開這個看板', '', 'quiet')}</div></section>`;
}

/* ---------- 彈出視窗 ---------- */
function open(title, body) {
  sheet.innerHTML = `<div class="head"><h2 id="st">${title}</h2><button class="btn quiet" data-act="close">關閉</button></div>${body}`;
  sheet.setAttribute('aria-labelledby', 'st');
  if (!sheet.open) sheet.showModal();
}
const pickPeople = sel => `<div class="chips">${Object.values(S.data.members).map(m => `<label class="chip"><input type="checkbox" name="who" value="${esc(m.id)}" ${sel.includes(m.id) ? 'checked' : ''}><span>${esc(m.name)}</span></label>`).join('')}</div>`;

function choreSheet(id) {
  const c = S.data.chores[id] || { repeat: 'daily', days: [new Date().getDay()], date: dateKey() };
  const radio = (v, t) => `<label class="chip"><input type="radio" name="repeat" value="${v}" ${c.repeat === v ? 'checked' : ''}><span>${t}</span></label>`;
  open(id ? '編輯家事' : '新增家事', `<form data-form="chore" data-id="${esc(id)}">
    <label>家事名稱<input name="title" required maxlength="40" value="${esc(c.title)}" placeholder="例如：洗碗"></label>
    <fieldset><legend>多久做一次</legend><div class="chips">${radio('daily', '每天')}${radio('weekly', '每週')}${radio('monthly', '每月')}${radio('once', '只有一次')}</div></fieldset>
    <fieldset class="if-weekly"><legend>星期幾</legend><div class="chips">${WEEK.map(d => `<label class="chip"><input type="checkbox" name="days" value="${d}" ${c.days?.includes(d) ? 'checked' : ''}><span>${DAYS[d]}</span></label>`).join('')}</div></fieldset>
    <label class="if-monthly">每月幾號<select name="monthDay">${Array.from({ length: 31 }, (_, i) => i + 1).map(d => `<option value="${d}" ${d === (c.monthDay || new Date().getDate()) ? 'selected' : ''}>${d} 日${d > 28 ? '（沒有這天就排月底）' : ''}</option>`).join('')}</select></label>
    <label class="if-once">日期<input type="date" name="date" value="${c.date || dateKey()}"></label>
    <fieldset><legend>由誰負責</legend>${pickPeople(assigneesOf(c))}<p class="hint">可以選好幾位一起做；都不選就是開放認領。</p></fieldset>
    <div class="row"><button class="btn primary">儲存</button>${id ? `<button type="button" class="btn danger" data-act="delChore" data-id="${esc(id)}">刪除家事</button>` : ''}</div></form>`);
}

function memberSheet(id, asMe) {
  const used = Object.values(S.data.members).map(m => m.color);
  const m = S.data.members[id] || { color: COLORS.find(c => !used.includes(c)) || COLORS[0] };
  open(id ? '編輯家人' : asMe ? '新增我自己' : '新增家人', `<form data-form="member" data-id="${esc(id)}" data-me="${asMe ? 1 : ''}">
    <label>名字<input name="name" required maxlength="12" value="${esc(m.name)}" placeholder="例如：媽媽"></label>
    <fieldset><legend>顏色</legend><div class="chips">${COLORS.map((c, i) => `<label class="swatch" style="--c:${soft(c)}"><input type="radio" name="color" value="${c}" aria-label="顏色 ${i + 1}" ${c === m.color ? 'checked' : ''}><span></span></label>`).join('')}</div></fieldset>
    <div class="row"><button class="btn primary">儲存</button>${id && id !== S.me ? `<button type="button" class="btn danger" data-act="delMember" data-id="${esc(id)}">移除家人</button>` : ''}</div></form>`);
}

/* ---------- 動作 ---------- */
// 今天的動作都以 eid（哪件家事的哪一次）為準；畫面過期找不到時就重畫
const itemOf = eid => [todayItems, upcoming].flatMap(f => f(S.data.chores, S.data.entries, S.data.members, dateKey())).find(i => i.eid === eid);
const setEntry = (eid, x) => {
  const i = itemOf(eid);
  if (!i) return render();
  write(store.save(S.code, 'entries', eid, entry(i.chore, eid, dateKey(), { early: i.early, ...x })));
};
let armed = null; // 刪除要按兩次
const confirmTwice = (el, msg) => {
  if (armed === el) { armed = null; return true; }
  armed = el; el.textContent = msg; return false;
};

const ACT = {
  close: () => sheet.close(),
  pickDay: k => { S.sel = k; render(); },
  month: n => { S.month = addMonths(S.month, Number(n)); S.sel = S.month === monthStart() ? dateKey() : S.month; render(); },
  tab: id => { if (id === 'calendar') { S.month = monthStart(); S.sel = dateKey(); } S.tab = id; render(); scrollTo(0, 0); },
  iam: id => { S.me = id; persist(); sheet.close(); render(); },
  newMe: () => memberSheet('', true),
  switchMe: () => open('現在是誰在用？', `<div class="people">${Object.values(S.data.members).map(m => `<button class="person" data-act="iam" data-id="${esc(m.id)}">${magnet(m, 'big')}<span>${esc(m.name)}</span></button>`).join('')}</div>`),
  leave: (id, el) => {
    if (!confirmTwice(el, '再按一次離開')) return;
    unsub?.(); S.code = S.me = S.data = null; S.tab = 'today'; persist(); render();
  },
  async claim(id, el) {
    const i = itemOf(id);
    if (!i) return render();
    el.disabled = true;
    try { if (!await store.claim(S.code, i.chore, id, S.me, dateKey())) toast('這件剛剛被別人認領了'); }
    catch (e) { fail(e); }
    if (el.isConnected) el.disabled = false;
  },
  done: id => { const ids = itemOf(id)?.assignees || [], by = ids.length ? ids : [S.me]; setEntry(id, { assignees: by, done: true, doneBys: by, doneAt: Date.now() }); },
  undo: id => setEntry(id, { assignees: itemOf(id)?.assignees }),
  snooze: id => { setEntry(id, { assignees: itemOf(id)?.assignees, snoozed: dateKey() }); toast('已移到「今天不做」'); },
  skip: (id, el) => { if (confirmTwice(el, '再按一次跳過')) setEntry(id, { skipped: true }); },
  unsnooze: id => setEntry(id, { assignees: itemOf(id)?.assignees }),
  early: () => open('提前做', `<p class="hint">點一下就會排進今天，由你認領。</p><ul class="list">${upcoming(S.data.chores, S.data.entries, S.data.members, dateKey()).map(i => `<li><button class="line" data-act="pullIn" data-id="${esc(i.eid)}">${magnets(i.assignees)}
    <span class="t"><strong>${esc(i.chore.title)}</strong><small>原定 ${md(i.occ)} 星期${DAYS[parseKey(i.occ).getDay()]}</small></span></button></li>`).join('')}</ul>`),
  pullIn: id => { setEntry(id, { early: true, assignees: [S.me] }); sheet.close(); },
  unearly: id => write(store.remove(S.code, 'entries', id)),
  assign: id => itemOf(id) && open(`「${esc(itemOf(id).chore.title)}」今天給誰做？`, `<form data-form="assign" data-id="${esc(id)}">${pickPeople(itemOf(id).assignees)}
    <p class="hint">可以選好幾位一起做，完成時每人各算一件。</p>
    <div class="row"><button class="btn primary">確定</button>${itemOf(id).assignees.length ? `<button type="button" class="btn quiet" data-act="unassign" data-id="${esc(id)}">放回，開放認領</button>` : ''}</div></form>`),
  unassign: id => { setEntry(id, {}); sheet.close(); },
  editChore: id => choreSheet(id),
  editMember: id => memberSheet(id),
  delChore: (id, el) => { if (confirmTwice(el, '再按一次刪除')) { sheet.close(); write(store.remove(S.code, 'chores', id)); } },
  delMember: (id, el) => { if (confirmTwice(el, '再按一次移除')) { sheet.close(); write(store.remove(S.code, 'members', id)); } },
  presets: () => {
    const have = Object.values(S.data.chores).map(c => c.title);
    const list = PRESETS.map((p, i) => [p, i]).filter(([p]) => !have.includes(p[0]));
    open('常見家事', list.length ? `<form data-form="presets"><div class="checks">${list.map(([p, i]) => `<label><input type="checkbox" name="p" value="${i}"><span>${p[0]}</span><small>${repeatText({ repeat: p[1], days: p[2] })}</small></label>`).join('')}</div>
      <p class="hint">之後可以再改時間和負責的人。</p><div class="row"><button class="btn primary">加入勾選的家事</button></div></form>` : '<p>常見家事都加入了。</p>');
  },
  async invite() {
    const url = `${location.origin}${location.pathname}#join=${S.code}`;
    const text = `一起用「歐拉做家事」！打開連結後，先「加入主畫面」，再從主畫面打開，輸入家庭代碼：${showCode(S.code)}`;
    try {
      if (navigator.share) await navigator.share({ text, url });
      else { await navigator.clipboard.writeText(`${text}\n${url}`); toast('邀請已複製，貼給家人就可以了'); }
    } catch (e) { if (e.name !== 'AbortError') toast('無法分享，請直接把代碼告訴家人'); }
  },
};
document.addEventListener('click', e => {
  const el = e.target.closest('[data-act]');
  if (el) ACT[el.dataset.act](el.dataset.id, el);
  else if (e.target === sheet) sheet.close();
});

const FORM = {
  async create(f) { const n = f.get('name').trim(); if (n) enter(await store.createFamily(n)); },
  async join(f) {
    const c = cleanCode(f.get('code'));
    if (c.length !== 12) return toast('代碼應該是 12 個字，請再檢查一次');
    if (!await store.exists(c)) return toast('找不到這個家庭，請確認代碼');
    history.replaceState(null, '', location.pathname); joinCode = ''; enter(c);
  },
  async chore(f, id) {
    const title = f.get('title').trim(), repeat = f.get('repeat'), days = f.getAll('days').map(Number);
    if (!title) return toast('請填家事名稱');
    if (repeat === 'weekly' && !days.length) return toast('請至少選一天');
    if (repeat === 'once' && !f.get('date')) return toast('請選日期');
    sheet.close();
    const assignees = f.getAll('who');
    const old = S.data.chores[id], monthDay = repeat === 'monthly' ? Number(f.get('monthDay')) : null;
    const plan = c => JSON.stringify([c.repeat, c.days || [], c.monthDay ?? null]);
    const same = old && plan(old) === plan({ repeat, days: repeat === 'weekly' ? days : [], monthDay });
    write(store.save(S.code, 'chores', id, {
      since: same ? old.since ?? null : dateKey(), // 改了時間就從今天重新起算
      title, repeat, days: repeat === 'weekly' ? days : [], monthDay, date: repeat === 'once' ? f.get('date') : null,
      assignees, assignee: assignees[0] ?? null, createdAt: old?.createdAt || Date.now(),
    }));
  },
  async assign(f, id) { sheet.close(); setEntry(id, { assignees: f.getAll('who') }); },
  async member(f, id, el) {
    const name = f.get('name').trim();
    if (!name) return toast('請填名字');
    const nid = await store.save(S.code, 'members', id, { name, color: f.get('color') });
    if (el.dataset.me) { S.me = nid; persist(); }
    sheet.close(); render();
  },
  async presets(f) {
    const picks = f.getAll('p');
    if (!picks.length) return toast('請至少勾選一項');
    sheet.close();
    picks.forEach((i, k) => { const [title, repeat, days = []] = PRESETS[i];
      write(store.save(S.code, 'chores', '', { title, repeat, days, date: null, assignees: [], assignee: null, createdAt: Date.now() + k })); });
  },
};
document.addEventListener('submit', async e => {
  e.preventDefault();
  const el = e.target, b = el.querySelector('button.btn:not([type=button])');
  b.disabled = true;
  try { await FORM[el.dataset.form](new FormData(el), el.dataset.id || '', el); } catch (x) { fail(x); }
  b.disabled = false;
});

/* ---------- 啟動 ---------- */
let day = dateKey(), week = weekStart();
const rollover = () => {
  if (day === dateKey()) return;
  day = dateKey();
  if (week !== weekStart() && S.code) { week = weekStart(); enter(S.code); } else render();
};
setInterval(rollover, 30000);
document.addEventListener('visibilitychange', rollover);
if ('serviceWorker' in navigator) navigator.serviceWorker.register('sw.js').catch(console.error);

try {
  store = await createStore();
  S.code ? enter(S.code) : render();
} catch (e) {
  console.error(e);
  root.innerHTML = `<main class="solo"><h1>連不上「歐拉做家事」</h1><p>請檢查網路。如果是第一次設定，請確認 config.js 的內容，以及 Firebase 已開啟匿名登入。</p><button class="btn primary" onclick="location.reload()">重新載入</button></main>`;
}
