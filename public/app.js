import { createStore, shared, entry } from './store.js';
import { assigneesOf, dateKey, parseKey, weekStart, monthStart, addMonths, todayItems, upcoming, dayItems, daysBetween, memberCounts, choreCounts, choreStats, byFreq, doneDays, everyOf, everyText, startMonths, samePhase, nextOcc, doneBysOf, isOn, tomorrowOf, newCode, cleanCode, showCode } from './logic.js';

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
const S = { code: saved.code || null, me: saved.me || null, tab: 'today', data: null, month: monthStart(), sel: dateKey(), period: 0, who: null, set: 'chores' };
let store, unsub, joinCode = cleanCode(location.hash.startsWith('#join=') ? location.hash : '');

const persist = () => localStorage.setItem(SESSION, JSON.stringify({ code: S.code, me: S.me }));
let toastTimer;
function toast(msg) {
  toastEl.textContent = msg;
  (sheet.open ? sheet : document.body).append(toastEl); // 彈出視窗會蓋住外面的東西
  toastEl.classList.add('on');
  clearTimeout(toastTimer); toastTimer = setTimeout(() => toastEl.classList.remove('on'), 3200);
}
const fail = e => { console.error(e); toast(navigator.onLine ? '沒有存成功，請再試一次' : '目前離線，連線後再試一次'); };
// 離線時寫入會先排隊，不等伺服器回應
const write = p => { p.catch(fail); };
// 改資料並顯示提示。list：[集合, id, 新內容（null 是刪除）]
function change(msg, list) {
  toast(msg);
  return Promise.all(list.map(([col, id, data]) => data ? store.save(S.code, col, id, data) : store.remove(S.code, col, id)));
}

function enter(code) {
  S.code = code; S.data = null; persist(); unsub?.();
  unsub = store.subscribe(code, d => { S.data = d; render(); }, fail);
  render();
}

/* ---------- 畫面 ---------- */
// 大頭貼存成小張的 data URL，跟家人資料放一起；沒有就用名字的第一個字
const photoOf = m => /^data:image\/(jpeg|png|webp);base64,/.test(m.photo || '') ? m.photo : '';
const magnet = (m, cls = '') => m
  ? `<span class="magnet ${cls} ${photoOf(m) ? 'pic' : ''}" style="--c:${soft(m.color)}" aria-hidden="true">${photoOf(m) ? `<img src="${esc(photoOf(m))}" alt="">` : esc([...(m.name || '')][0])}</span>`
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
  : c.repeat === 'monthly' ? (everyOf(c) === 1 ? `每月 ${c.monthDay} 日` : `${everyText(c.every)}・下次 ${ymd(isOn(c, dateKey()) ? dateKey() : nextOcc(c, dateKey()))}`)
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
const ymd = k => (k.slice(0, 4) === dateKey().slice(0, 4) ? '' : `${k.slice(0, 4)}/`) + md(k);
const md = k => `${parseKey(k).getMonth() + 1}/${parseKey(k).getDate()}`;
const GEAR = `<svg viewBox="0 0 24 24" width="26" height="26" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3.2"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-2.8 1.17V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-2.9-1.18l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 3.1 14H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.18-2.9l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 10 3.1V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 2.9 1.18l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 20.9 10H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>`;

function main() {
  const { family, members, chores, entries } = S.data, now = new Date();
  const items = todayItems(chores, entries, members, dateKey(now));
  const active = items.filter(i => !i.off), left = active.filter(i => !i.done).length;
  const line = !items.length ? '今天沒有排家事' : left ? `今天還剩 <b>${left}</b> 件` : active.length ? '今天的家事都做完了' : '今天先休息';
  const tabs = [['today', '今天'], ['calendar', '日曆'], ['records', '紀錄']];
  return `<header><div><p class="sub">${esc(family.name)}・${now.getMonth() + 1}月${now.getDate()}日 星期${DAYS[now.getDay()]}</p>
    <h1>${line}</h1></div>
    <div class="tools"><button class="gear" data-act="tab" data-id="settings" aria-label="設定" ${S.tab === 'settings' ? 'aria-current="page"' : ''}>${GEAR}</button>
    <button class="me" data-act="editMember" data-id="${esc(S.me)}" aria-label="編輯${esc(members[S.me].name)}的資料">${magnet(members[S.me], 'big')}</button></div></header>
  ${active.length ? `<div class="bar" aria-hidden="true">${active.map(i => `<i class="${i.done ? 'd' : i.assignees.length ? 'c' : ''}"></i>`).join('')}</div>` : ''}
  ${shared ? '' : `<p class="note">試用模式：資料只在這台裝置，家人還看不到。</p>`}
  <main>${S.tab === 'today' ? today(items) : S.tab === 'calendar' ? calendar() : S.tab === 'settings' ? settings() : records()}</main>
  <nav>${tabs.map(([k, t]) => `<button data-act="tab" data-id="${k}" ${S.tab === k ? 'aria-current="page"' : ''}>${t}</button>`).join('')}</nav>`;
}

// 家事欄的頭像與文字；給了 act 就整欄都能點
const face = (act, id, ids, title, meta) => {
  const body = `${magnets(ids)}<span class="t"><strong>${esc(title)}</strong>${meta ? `<small>${meta}</small>` : ''}</span>`;
  return act ? `<button class="face" data-act="${act}" data-id="${esc(id)}" aria-haspopup="dialog">${body}</button>` : `<div class="face">${body}</div>`;
};
const offText = i => i.skipped ? '已跳過' : i.snoozed ? '延到明天' : '';

function today(items) {
  if (!Object.keys(S.data.chores).length) return `<section class="blank"><h2>還沒有家事</h2><p>先從常見的家事挑幾樣，或自己新增。</p>
    <div class="row">${btn('presets', '挑選常見家事', '', 'primary')}${btn('editChore', '自己新增')}</div></section>`;
  const { members } = S.data;
  const card = i => {
    const id = i.eid, ids = i.done ? i.doneBys : i.assignees, who = names(ids), mine = i.assignees.includes(S.me);
    const meta = [offText(i), i.overdue ? `<span class="late">晚了 ${i.overdue} 天</span>` : '', i.early ? `提前做，原定 ${md(i.occ)}` : '',
      who ? who + (i.done ? '完成' : '') : i.done ? '已完成' : ''].filter(Boolean).join('・');
    const acts = i.done ? ''
      : i.off ? btn('restore', '改回今天做', id)
      : i.early ? btn('unearly', '不提前', id, 'quiet') + btn('done', '完成', id, mine ? 'primary' : '')
      : `<button class="btn quiet moon" data-act="defer" data-id="${esc(id)}" aria-label="跳過或延後「${esc(i.chore.title)}」">${MOON}</button>` + (
        !i.assignees.length ? btn('assign', '指派', id) + btn('claim', '我來做', id, 'primary')
        : btn('done', '完成', id, mine ? 'primary' : ''));
    return `<li class="card ${i.done ? 'done' : ''}">${face(i.done ? 'doers' : i.off ? '' : 'assign', id, ids, i.chore.title, meta)}${acts ? `<div class="acts">${acts}</div>` : ''}</li>`;
  };
  const col = (title, list, empty, extra = '') => `<section class="col"><h2>${title}<span>${list.length}</span></h2>
    ${list.length ? `<ul>${list.map(card).join('')}</ul>` : `<p class="empty-col">${empty}</p>`}${extra}</section>`;
  const open = items.filter(i => !i.done && !i.off), off = items.filter(i => i.off), claimed = open.filter(i => i.assignees.length);
  claimed.sort((a, b) => b.assignees.includes(S.me) - a.assignees.includes(S.me));
  return `<div class="board">${col('還沒人做', open.filter(i => !i.assignees.length), claimed.length ? '都有人認領了' : '沒有要做的家事', upcoming(S.data.chores, S.data.entries, members, dateKey()).length ? `<div class="row">${btn('early', '提前做之後的家事')}</div>` : '')}
    ${col('已認領', claimed, '還沒有人認領')}
    ${col('做完了', items.filter(i => i.done), '完成的家事會出現在這裡')}
    ${off.length ? col('今天不做', off, '') : ''}</div>`;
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
      const meta = [i.overdue ? `<span class="late">晚了 ${i.overdue} 天</span>` : '', offText(i), i.early ? `提前做，原定 ${md(i.occ)}` : '', i.done ? (who || '已') + '完成' : who || '開放認領'].filter(Boolean).join('・');
      return `<li class="card ${i.done ? 'done' : ''}">${face(i.done ? 'doers' : '', i.eid, ids, i.chore.title, meta)}</li>`;
    }).join('')}</ul>` : `<p class="empty-col">${past ? '這天沒有完成的家事' : '這天沒有排家事'}</p>`}</section></div>`;
}

/* ---------- 紀錄 ---------- */
// S.period：'week' 或往前幾個月（0、-1、-2）。資料只載入到兩個月前
const range = p => p === 'week' ? [weekStart()] : [addMonths(monthStart(), Number(p)), addMonths(monthStart(), Number(p) + 1)];
const monthName = n => `${parseKey(addMonths(monthStart(), n)).getMonth() + 1}月`;
const periodName = p => p === 'week' ? '這週' : Number(p) === 0 ? '這個月' : monthName(Number(p));
const seg = (act, now, opts, label) => `<div class="seg" role="group" aria-label="${label}">${opts.map(([k, t]) => `<button data-act="${act}" data-id="${k}" aria-pressed="${String(k) === String(now)}">${t}</button>`).join('')}</div>`;
const CROWN = `<svg class="crown" viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M3 7l4.5 4L12 4l4.5 7L21 7l-2 12H5z"/></svg>`;

const ago = d => d ? d === 1 ? '昨天' : `${d} 天前` : '今天';

function records() {
  const { members, chores, entries } = S.data, now = S.period === 'week' || Number(S.period) === 0;
  const n = memberCounts(entries, ...range(S.period)), score = id => n[id] || 0;
  const rank = Object.values(members).sort((a, b) => score(b.id) - score(a.id)), top = score(rank[0].id);
  const first = rank.filter(m => top && score(m.id) === top), second = rank.find(m => score(m.id) < top);
  const who = names(first.map(m => m.id)), gap = top - score(S.me);
  const line = !top ? (now ? '還沒有人得分，第一件等你來做' : '這段時間沒有紀錄')
    : first.length > 1 ? `${who}並列第一`
    : now ? `${who}領先${second ? ` ${top - score(second.id)} 件` : '中'}` : `${who}是${periodName(S.period)}冠軍`;
  const chase = now && top && gap ? `你再做 ${gap} 件就追上了` : '';
  const race = rank.map(m => `<button class="racer" data-act="who" data-id="${esc(m.id)}" aria-pressed="${m.id === S.who}" aria-label="${esc(m.name)}，${score(m.id)} 件，看詳細成績">
    <span class="track">${top && score(m.id) === top ? CROWN : ''}<b>${score(m.id)}</b><i style="--c:${soft(m.color)};height:${top ? score(m.id) / top * 110 : 0}px"></i></span>${magnet(m)}<span class="nm">${esc(m.name)}</span></button>`).join('');

  const p = members[S.who] || members[S.me], mine = choreCounts(entries, p.id, ...range(S.period)), most = mine[0]?.[1];
  const place = rank.findIndex(m => score(m.id) === score(p.id)) + 1;
  const months = [-2, -1, 0].map(k => `<div><b>${memberCounts(entries, ...range(k))[p.id] || 0}</b><span>${k ? monthName(k) : '這個月'}</span></div>`).join('');
  const bars = mine.map(([id, c]) => `<li><span>${esc(chores[id]?.title || '已刪除的家事')}</span><span class="n">${c} 次</span>
    <span class="meter"><i style="width:${c / most * 100}%;background:${soft(p.color)}"></i></span></li>`).join('');

  // 一次性的家事，做完或跳過後只留到月底
  const list = Object.values(chores).filter(c => { const e = entries[c.id]; return c.repeat !== 'once' || !(e?.done || e?.skipped) || e.date >= monthStart(); })
    .sort((a, b) => (a.createdAt || 0) - (b.createdAt || 0));
  const stat = c => {
    const s = choreStats(entries, c.id, dateKey()), d = s.last && daysBetween(s.last.date, dateKey());
    return `<li><button class="line" data-act="choreLog" data-id="${esc(c.id)}" aria-haspopup="dialog"><span class="t"><strong>${esc(c.title)}</strong><small>${s.last ? `上次 ${ymd(s.last.date)}（${ago(d)}）` : '最近還沒有人做過'}</small></span>
      <span class="num"><b>${s.week}</b>這週</span><span class="num"><b>${s.month}</b>這個月</span></button></li>`;
  };
  return `<div class="cal"><div><section><h2 class="h">家事競賽</h2>
    ${seg('period', S.period, [['week', '這週'], [0, '這個月'], [-1, monthName(-1)], [-2, monthName(-2)]], '統計期間')}
    <p class="lead" aria-live="polite"><strong>${line}</strong>${chase ? `<span>${chase}</span>` : ''}</p>
    <div class="race">${race}</div><p class="hint">完成一件得一分，一起做的每人各得一分。點家人看詳細成績。</p></section>
  <section class="panel"><div class="who">${magnet(p, 'big')}<div><h2>${esc(p.name)}的成績</h2><p class="sub">${periodName(S.period)} ${score(p.id)} 件${score(p.id) ? `・第 ${place} 名` : ''}</p></div></div>
    <div class="months">${months}</div>
    <h3>${periodName(S.period)}做了哪些家事</h3>${bars ? `<ul class="tally">${bars}</ul>` : '<p class="hint">還沒有完成的家事</p>'}</section></div>
  <section><h2 class="h">每項家事</h2>${list.length ? byFreq(list).map(([t, l]) => `<h3>${t}</h3><ul class="list">${l.map(stat).join('')}</ul>`).join('') : '<p class="empty-col">還沒有家事</p>'}</section></div>`;
}

// 單一家事的詳細頁：S.log 是 { 家事 id, 正在看的月份 }
function choreLog() {
  const { chores, entries } = S.data, { id, month } = S.log, c = chores[id], today = dateKey();
  if (!c) return;
  const s = choreStats(entries, id, today), days = doneDays(entries, id, month), first = parseKey(month);
  const y = first.getFullYear(), m = first.getMonth(), keys = Object.keys(days).sort().reverse();
  const oldest = Object.values(entries).filter(e => e.done && e.choreId === id).reduce((a, e) => e.date < a ? e.date : a, addMonths(monthStart(), -2));
  const cells = Array.from({ length: new Date(y, m + 1, 0).getDate() }, (_, i) => {
    const k = dateKey(new Date(y, m, i + 1)), by = days[k];
    return `<span class="dd${by ? ' hit' : ''}${k === today ? ' now' : ''}" style="${i ? '' : `grid-column:${(first.getDay() + 6) % 7 + 1};`}${by ? `--c:${paint(by) || 'var(--ok)'}` : ''}"><b>${i + 1}</b></span>`;
  }).join('');
  open(esc(c.title), `<p class="hint">${repeatText(c)}</p>
    <div class="months"><div><b>${s.last ? ymd(s.last.date) : '—'}</b><span>${s.last ? `上次（${ago(daysBetween(s.last.date, today))}）` : '上次'}</span></div>
      <div><b>${s.week}</b><span>這週次數</span></div><div><b>${s.month}</b><span>這個月次數</span></div></div>
    <div class="cal-head log"><button class="btn quiet" data-act="logMonth" data-id="-1" aria-label="上個月" ${month <= monthStart(parseKey(oldest)) ? 'disabled' : ''}>‹</button>
      <h3 aria-live="polite">${y}年${m + 1}月</h3><button class="btn quiet" data-act="logMonth" data-id="1" aria-label="下個月" ${month >= monthStart() ? 'disabled' : ''}>›</button></div>
    <div class="grid" aria-hidden="true">${WEEK.map(w => `<span class="dow">${DAYS[w]}</span>`).join('')}${cells}</div>
    ${keys.length ? `<ul class="log-list">${keys.map(k => `<li>${magnets(days[k])}<span>${md(k)} 星期${DAYS[parseKey(k).getDay()]}</span><span class="n">${names(days[k])}</span></li>`).join('')}</ul>` : '<p class="empty-col">這個月沒有做過</p>'}`);
}

/* ---------- 設定 ---------- */
const settings = () => `<div class="cal-head"><h2>設定</h2>${btn('tab', '回到今天', 'today', 'quiet')}</div>
  ${seg('setTab', S.set, [['chores', '家事設定'], ['family', '家人設定']], '設定項目')}${S.set === 'chores' ? choreList() : familyTab()}`;

function choreList() {
  const { entries } = S.data;
  const list = Object.values(S.data.chores).filter(c => !(c.repeat === 'once' && (entries[c.id]?.done || entries[c.id]?.skipped)))
    .sort((a, b) => (a.createdAt || 0) - (b.createdAt || 0));
  const row = c => `<li><button class="line" data-act="editChore" data-id="${esc(c.id)}">${magnets(assigneesOf(c))}
    <span class="t"><strong>${esc(c.title)}</strong><small>${c.repeat === 'daily' ? '' : repeatText(c) + '・'}${names(assigneesOf(c)) ? `固定由${names(assigneesOf(c))}做` : '開放認領'}</small></span><span class="edit">編輯</span></button></li>`;
  return `<div class="row">${btn('editChore', '新增家事', '', 'primary')}${btn('presets', '挑選常見家事')}</div>
  ${byFreq(list).map(([t, l]) => `<section class="freq"><h2 class="h">${t}<span>${l.length}</span></h2><ul class="list">${l.map(row).join('')}</ul></section>`).join('')}`;
}

function familyTab() {
  return `<section><div class="row">${btn('editMember', '新增家人', '', 'primary')}</div><ul class="list">${Object.values(S.data.members).map(m => `<li>
    <button class="line" data-act="editMember" data-id="${esc(m.id)}">${magnet(m)}<span class="t"><strong>${esc(m.name)}${m.id === S.me ? '（我）' : ''}</strong></span><span class="edit">編輯</span></button></li>`).join('')}</ul></section>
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
    <label class="if-monthly">每幾個月<select name="every">${Array.from({ length: 12 }, (_, i) => i + 1).map(n => `<option value="${n}" ${n === everyOf(c) ? 'selected' : ''}>${everyText(n)}</option>`).join('')}</select></label>
    <label class="if-monthly">幾號<select name="monthDay">${Array.from({ length: 31 }, (_, i) => i + 1).map(d => `<option value="${d}" ${d === (c.monthDay || new Date().getDate()) ? 'selected' : ''}>${d} 日${d > 28 ? '（沒有這天就排月底）' : ''}</option>`).join('')}</select></label>
    <label class="if-monthly" data-start hidden>下一次是哪個月<select name="start"></select></label>
    <label class="if-once">日期<input type="date" name="date" value="${c.date || dateKey()}"></label>
    <fieldset><legend>由誰負責</legend>${pickPeople(assigneesOf(c))}<p class="hint">可以選好幾位一起做；都不選就是開放認領。</p></fieldset>
    <div class="row"><button class="btn primary">儲存</button>${id ? `<button type="button" class="btn danger" data-act="delChore" data-id="${esc(id)}">刪除家事</button>` : ''}</div></form>`);
  fillStart(sheet.querySelector('form'), c.start);
}
// 隔好幾個月才做一次的，要選從哪個月開始；選項跟著間隔和日期變
function fillStart(form, want) {
  const { start, every, monthDay } = form.elements, n = Number(every.value), opts = startMonths(Number(monthDay.value), n, dateKey());
  const pick = want && opts.find(k => samePhase(k, want, n));
  start.innerHTML = opts.map(k => `<option value="${k}" ${k === pick ? 'selected' : ''}>${Number(k.slice(0, 4))}年${Number(k.slice(5, 7))}月</option>`).join('');
  form.querySelector('[data-start]').hidden = n === 1;
}

function memberSheet(id, asMe) {
  const used = Object.values(S.data.members).map(m => m.color);
  const m = S.data.members[id] || { color: COLORS.find(c => !used.includes(c)) || COLORS[0] };
  open(id ? '編輯家人' : asMe ? '新增我自己' : '新增家人', `<form data-form="member" data-id="${esc(id)}" data-me="${asMe ? 1 : ''}">
    <div class="photo"><span class="face-now">${magnet(m, 'huge')}</span><div><label class="btn pick">${photoOf(m) ? '換一張照片' : '上傳大頭貼'}<input type="file" accept="image/*" data-photo></label>
      <button type="button" class="btn quiet" data-act="noPhoto" ${photoOf(m) ? '' : 'hidden'}>移除照片</button></div><input type="hidden" name="photo" value="${esc(photoOf(m))}"></div>
    <div class="crop" hidden><div class="stage"><canvas width="480" height="480" tabindex="0" role="img" aria-label="裁切範圍，用方向鍵移動照片"></canvas></div>
      <label>縮放<input type="range" data-zoom min="1" max="${MAXZ}" step="0.01" value="1"></label>
      <p class="hint">拖曳照片調整位置，用雙指或拉桿放大。</p></div>
    <label>名字<input name="name" required maxlength="12" value="${esc(m.name)}" placeholder="例如：媽媽"></label>
    <fieldset><legend>顏色</legend><div class="chips">${COLORS.map((c, i) => `<label class="swatch" style="--c:${soft(c)}"><input type="radio" name="color" value="${c}" aria-label="顏色 ${i + 1}" ${c === m.color ? 'checked' : ''}><span></span></label>`).join('')}</div></fieldset>
    <div class="row"><button class="btn primary">儲存</button>${id && id !== S.me ? `<button type="button" class="btn danger" data-act="delMember" data-id="${esc(id)}">移除家人</button>` : ''}</div></form>`);
  crop = null; bindStage(sheet.querySelector('form'));
}

const previewFace = form => {
  const f = new FormData(form), m = { name: f.get('name').trim(), color: f.get('color'), photo: f.get('photo') };
  form.querySelector('.face-now').innerHTML = magnet(m, 'huge');
  form.querySelector('.pick').firstChild.data = m.photo ? '換一張照片' : '上傳大頭貼';
  form.querySelector('[data-act=noPhoto]').hidden = !m.photo;
};
/* 裁切：crop 記住照片、中心點（照片座標）和放大倍數，一有變動就更新要存的大頭貼 */
let crop = null;
const SIZE = 192, MAXZ = 4;
async function loadPhoto(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image(); img.src = url; await img.decode();
    const k = Math.min(1, 1600 / Math.max(img.naturalWidth, img.naturalHeight)); // 先縮小，拖曳才順
    const cv = Object.assign(document.createElement('canvas'), { width: Math.max(1, Math.round(img.naturalWidth * k)), height: Math.max(1, Math.round(img.naturalHeight * k)) });
    const g = cv.getContext('2d');
    g.fillStyle = '#fff'; g.fillRect(0, 0, cv.width, cv.height); g.drawImage(img, 0, 0, cv.width, cv.height);
    return { cv, x: cv.width / 2, y: cv.height / 2, z: 1 };
  } finally { URL.revokeObjectURL(url); }
}
const cropSide = () => Math.min(crop.cv.width, crop.cv.height) / crop.z;
function drawCrop(target) {
  const s = cropSide(), g = target.getContext('2d');
  g.imageSmoothingQuality = 'high';
  g.drawImage(crop.cv, crop.x - s / 2, crop.y - s / 2, s, s, 0, 0, target.width, target.height);
  return target;
}
function moveCrop(form, x, y, z = crop.z) {
  crop.z = Math.min(MAXZ, Math.max(1, z));
  const h = cropSide() / 2, keep = (v, max) => Math.min(max - h, Math.max(h, v)); // 不能拖出照片外
  crop.x = keep(x, crop.cv.width); crop.y = keep(y, crop.cv.height);
  drawCrop(form.querySelector('.stage canvas'));
  form.querySelector('[data-zoom]').value = crop.z;
}
function useCrop(form) {
  const out = Object.assign(document.createElement('canvas'), { width: SIZE, height: SIZE });
  form.elements.photo.value = drawCrop(out).toDataURL('image/jpeg', .82);
  previewFace(form);
}
function bindStage(form) {
  const cv = form.querySelector('.stage canvas'), at = new Map();
  const spread = () => { const [a, b] = [...at.values()]; return Math.hypot(a[0] - b[0], a[1] - b[1]); };
  cv.addEventListener('pointerdown', e => { if (!crop || at.size > 1) return; cv.setPointerCapture(e.pointerId); at.set(e.pointerId, [e.clientX, e.clientY]); });
  cv.addEventListener('pointermove', e => {
    const old = at.get(e.pointerId);
    if (!old || !crop) return;
    const d0 = at.size > 1 && spread(), k = cropSide() / cv.clientWidth / at.size;
    at.set(e.pointerId, [e.clientX, e.clientY]);
    moveCrop(form, crop.x - (e.clientX - old[0]) * k, crop.y - (e.clientY - old[1]) * k, d0 ? crop.z * spread() / d0 : crop.z);
  });
  const end = e => { if (at.delete(e.pointerId) && crop) useCrop(form); };
  cv.addEventListener('pointerup', end); cv.addEventListener('pointercancel', end);
  cv.addEventListener('keydown', e => {
    const [dx, dy] = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key] || [];
    if (dx === undefined || !crop) return;
    e.preventDefault(); const k = cropSide() / 20; moveCrop(form, crop.x + dx * k, crop.y + dy * k); useCrop(form);
  });
  form.querySelector('[data-zoom]').addEventListener('input', e => { if (crop) { moveCrop(form, crop.x, crop.y, Number(e.target.value)); useCrop(form); } });
}
document.addEventListener('change', async e => {
  const form = e.target.form;
  if (form?.dataset.form === 'chore' && ['every', 'monthDay'].includes(e.target.name)) return fillStart(form, form.elements.start.value);
  if (form?.dataset.form !== 'member') return;
  if ('photo' in e.target.dataset) {
    const file = e.target.files[0];
    if (!file) return;
    try { crop = await loadPhoto(file); form.querySelector('.crop').hidden = false; moveCrop(form, crop.x, crop.y); useCrop(form); }
    catch (x) { console.error(x); return toast('這張照片打不開，請換一張'); }
    finally { e.target.value = ''; }
  }
  previewFace(form);
});

/* ---------- 動作 ---------- */
// 今天的動作都以 eid（哪件家事的哪一次）為準；畫面過期找不到時就重畫
const itemOf = eid => [todayItems, upcoming].flatMap(f => f(S.data.chores, S.data.entries, S.data.members, dateKey())).find(i => i.eid === eid);
const setEntry = (eid, x, msg) => {
  const i = itemOf(eid);
  if (!i) return render();
  write(change(`「${i.chore.title}」${msg}`, [['entries', eid, entry(i.chore, eid, dateKey(), { early: i.early, ...x })]]));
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
  tab: id => { if (id === 'calendar') { S.month = monthStart(); S.sel = dateKey(); } if (id === 'records') { S.period = 0; S.who = S.me; } S.tab = id; render(); scrollTo(0, 0); },
  setTab: k => { S.set = k; render(); },
  period: k => { S.period = k; render(); },
  who: id => { S.who = id; render(); },
  iam: id => { S.me = id; persist(); sheet.close(); render(); },
  newMe: () => memberSheet('', true),
  leave: (id, el) => {
    if (!confirmTwice(el, '再按一次離開')) return;
    unsub?.(); S.code = S.me = S.data = null; S.tab = 'today'; persist(); render();
  },
  async claim(id, el) {
    const i = itemOf(id);
    if (!i) return render();
    el.disabled = true;
    try { await store.claim(S.code, i.chore, id, S.me, dateKey()) ? toast(`「${i.chore.title}」由你來做`) : toast('這件剛剛被別人認領了'); }
    catch (e) { fail(e); }
    if (el.isConnected) el.disabled = false;
  },
  done: id => { const ids = itemOf(id)?.assignees || [], by = ids.length ? ids : [S.me]; setEntry(id, { assignees: by, done: true, doneBys: by, doneAt: Date.now() }, '完成了'); },
  undo: id => { sheet.close(); setEntry(id, { assignees: itemOf(id)?.assignees }, '改回還沒做'); },
  defer: id => {
    const i = itemOf(id);
    if (!i) return render();
    const again = isOn(i.chore, tomorrowOf(dateKey())); // 明天本來就有，延後等於跳過
    open(`「${esc(i.chore.title)}」今天不做？`, `<p class="hint">${again ? '這件明天本來就有排，今天直接跳過就好。' : '跳過就等下次排定的日子；延後的話，明天會再出現。'}</p>
      <div class="row">${again ? '' : btn('snooze', '延到明天', id, 'primary')}${btn('skip', i.chore.repeat === 'once' ? '直接跳過，不做了' : '直接跳過這次', id, again ? 'primary' : '')}</div>`);
  },
  snooze: id => { sheet.close(); setEntry(id, { assignees: itemOf(id)?.assignees, snoozed: dateKey() }, '延到明天'); },
  skip: id => { sheet.close(); setEntry(id, { assignees: itemOf(id)?.assignees, skipped: true }, '跳過了'); },
  restore: id => setEntry(id, { assignees: itemOf(id)?.assignees }, '改回今天做'),
  doers: id => {
    const e = S.data.entries[id];
    if (!e?.done) return render();
    open(`「${esc(S.data.chores[e.choreId]?.title || '已刪除的家事')}」是誰做的？`, `<form data-form="doers" data-id="${esc(id)}">${pickPeople(doneBysOf(e))}
      <p class="hint">可以選好幾位，每人各算一件。</p><div class="row"><button class="btn primary">確定</button>${itemOf(id)?.done ? `<button type="button" class="btn quiet" data-act="undo" data-id="${esc(id)}">復原成還沒做</button>` : ''}</div></form>`);
  },
  choreLog: id => { S.log = { id, month: monthStart() }; choreLog(); },
  logMonth: n => { S.log.month = addMonths(S.log.month, Number(n)); choreLog(); sheet.querySelector(`[data-act=logMonth][data-id="${n}"]:not(:disabled)`)?.focus(); },
  early: () => open('提前做', `<p class="hint">點一下就會排進今天，由你認領。</p><ul class="list">${upcoming(S.data.chores, S.data.entries, S.data.members, dateKey()).map(i => `<li><button class="line" data-act="pullIn" data-id="${esc(i.eid)}">${magnets(i.assignees)}
    <span class="t"><strong>${esc(i.chore.title)}</strong><small>原定 ${md(i.occ)} 星期${DAYS[parseKey(i.occ).getDay()]}</small></span></button></li>`).join('')}</ul>`),
  pullIn: id => { setEntry(id, { early: true, assignees: [S.me] }, '排進今天'); sheet.close(); },
  unearly: id => write(change('不提前做了', [['entries', id, null]])),
  assign: id => itemOf(id) && open(`「${esc(itemOf(id).chore.title)}」今天給誰做？`, `<form data-form="assign" data-id="${esc(id)}">${pickPeople(itemOf(id).assignees)}
    <p class="hint">可以選好幾位一起做，完成時每人各算一件。</p>
    <div class="row"><button class="btn primary">確定</button>${itemOf(id).assignees.length ? `<button type="button" class="btn quiet" data-act="unassign" data-id="${esc(id)}">放回，開放認領</button>` : ''}</div></form>`),
  unassign: id => { setEntry(id, {}, '開放認領'); sheet.close(); },
  editChore: id => choreSheet(id),
  noPhoto: (id, el) => { crop = null; el.form.querySelector('.crop').hidden = true; el.form.elements.photo.value = ''; previewFace(el.form); },
  editMember: id => memberSheet(id),
  delChore: (id, el) => { if (confirmTwice(el, '再按一次刪除')) { sheet.close(); write(change(`已刪除「${S.data.chores[id]?.title}」`, [['chores', id, null]])); } },
  delMember: (id, el) => { if (confirmTwice(el, '再按一次移除')) { sheet.close(); write(change(`已移除${S.data.members[id]?.name}`, [['members', id, null]])); } },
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
sheet.addEventListener('close', () => document.body.append(toastEl));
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
    const every = repeat === 'monthly' ? Number(f.get('every')) : 1;
    let start = every > 1 ? f.get('start') : null;
    const plan = c => JSON.stringify([c.repeat, c.days || [], c.monthDay ?? null, everyOf(c)]);
    const same = old && plan(old) === plan({ repeat, days: repeat === 'weekly' ? days : [], monthDay, every }) && (every === 1 || samePhase(old.start, start, every));
    if (same) start = old.start ?? null;
    write(change(`已儲存「${title}」`, [['chores', id || newCode(), {
      since: same ? old.since ?? null : dateKey(), // 改了時間就從今天重新起算
      title, repeat, days: repeat === 'weekly' ? days : [], monthDay, every, start, date: repeat === 'once' ? f.get('date') : null,
      assignees, assignee: assignees[0] ?? null, createdAt: old?.createdAt || Date.now(),
    }]]));
  },
  async assign(f, id) { sheet.close(); setEntry(id, { assignees: f.getAll('who') }, f.getAll('who').length ? '指派好了' : '開放認領'); },
  async doers(f, id) {
    const e = S.data.entries[id], by = f.getAll('who');
    if (!by.length) return toast('請至少選一位');
    sheet.close();
    if (!e?.done) return toast('這件已經改回還沒做');
    write(change('已更新是誰做的', [['entries', id, { ...e, doneBys: by, doneBy: by[0] }]]));
  },
  async member(f, id, el) {
    const name = f.get('name').trim();
    if (!name) return toast('請填名字');
    const nid = id || newCode(), data = { name, color: f.get('color'), photo: f.get('photo') || null };
    if (el.dataset.me) { await store.save(S.code, 'members', nid, data); S.me = nid; persist(); }
    else write(change(`已儲存${name}`, [['members', nid, data]]));
    sheet.close(); render();
  },
  async presets(f) {
    const picks = f.getAll('p');
    if (!picks.length) return toast('請至少勾選一項');
    sheet.close();
    write(change(`已加入 ${picks.length} 件家事`, picks.map((i, k) => { const [title, repeat, days = []] = PRESETS[i];
      return ['chores', newCode(), { title, repeat, days, date: null, assignees: [], assignee: null, createdAt: Date.now() + k }]; })));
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
