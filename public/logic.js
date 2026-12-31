// 純邏輯，不碰畫面與資料庫
export const dateKey = (d = new Date()) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
export const parseKey = k => { const [y, m, d] = k.split('-').map(Number); return new Date(y, m - 1, d); };
export const weekStart = (d = new Date()) =>
  dateKey(new Date(d.getFullYear(), d.getMonth(), d.getDate() - ((d.getDay() + 6) % 7)));
export const monthStart = (d = new Date()) => dateKey(new Date(d.getFullYear(), d.getMonth(), 1));
export const addMonths = (key, n) => { const d = parseKey(key); return dateKey(new Date(d.getFullYear(), d.getMonth() + n, 1)); };
export const tomorrowOf = key => addDays(key, 1);
export const daysBetween = (a, b) => Math.round((parseKey(b) - parseKey(a)) / 864e5);

// 每月家事：該月沒有那一天（例如 31 日）就排在月底
export const isMonthDay = (monthDay, today) => {
  const d = parseKey(today), last = new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate();
  return d.getDate() === Math.min(monthDay, last);
};

// 每隔幾個月：chore.every 是間隔（舊資料沒有，等於 1），chore.start 是第一次那個月的 1 號
export const everyOf = c => c.every || 1;
const monthIndex = key => { const [y, m] = key.split('-').map(Number); return y * 12 + m; };
const isMonthOn = (c, key) => {
  if (everyOf(c) === 1 || !c.start) return true;
  const gap = monthIndex(key) - monthIndex(c.start);
  return gap >= 0 && gap % c.every === 0;
};
export const everyText = n => n === 1 ? '每月' : n === 6 ? '每半年' : n === 12 ? '每一年' : `每 ${n} 個月`;
// 可以選的起始月：從日期還沒過的那個月開始，共 every 個（再往後就重複了）
export const startMonths = (monthDay, every, today) => {
  const last = d => new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate(), t = parseKey(today);
  const first = Math.min(monthDay, last(t)) >= t.getDate() ? 0 : 1;
  return Array.from({ length: every }, (_, i) => addMonths(monthStart(t), first + i));
};
export const samePhase = (a, b, every) => (monthIndex(a) - monthIndex(b)) % every === 0;

// 一次性家事只有一筆紀錄；重複家事每個排定日一筆（occ 是排定日，不一定是實際做的那天）
export const entryId = (chore, occ) => chore.repeat === 'once' ? chore.id : `${chore.id}_${occ}`;
// 負責人和完成的人都可以有好幾位；舊資料只有單一的 assignee／doneBy
export const assigneesOf = x => x?.assignees ?? (x?.assignee ? [x.assignee] : []);
export const doneBysOf = e => e?.doneBys ?? (e?.doneBy ? [e.doneBy] : []);
export const currentAssignees = (chore, entry) => assigneesOf(entry || chore);

const addDays = (key, n) => { const d = parseKey(key); return dateKey(new Date(d.getFullYear(), d.getMonth(), d.getDate() + n)); };
export const isOn = (c, key) => c.repeat === 'daily' || (c.repeat === 'weekly' ? (c.days || []).includes(parseKey(key).getDay())
  : c.repeat === 'monthly' ? isMonthDay(c.monthDay, key) && isMonthOn(c, key) : c.date === key);
// 新增或改過時間的家事從那天起算，之前的日子不算漏做
const startOf = c => c.since || (c.createdAt ? dateKey(new Date(c.createdAt)) : '');

const span = c => c.repeat === 'monthly' ? 31 * everyOf(c) : 31; // 往前往後最多找幾天

// 最近一次排定日（含今天）。每週、每月沒做完會一直留到下一次排定日；每天的不累積
export function currentOcc(c, today) {
  if (c.repeat === 'daily') return today;
  if (c.repeat === 'once') return c.date <= today ? c.date : null;
  for (let i = 0, k = today; i <= span(c) && k >= startOf(c); i++, k = addDays(k, -1)) if (isOn(c, k)) return k;
  return null;
}
export function nextOcc(c, today) {
  if (c.repeat === 'daily') return null;
  if (c.repeat === 'once') return c.date > today ? c.date : null;
  for (let i = 1; i <= span(c); i++) { const k = addDays(today, i); if (isOn(c, k)) return k; }
  return null;
}

const item = (chore, occ, entry, members, today) => {
  const done = !!entry?.done;
  const snoozed = !done && entry?.snoozed === today; // 只管當天，隔天自動回來
  const skipped = !done && !!entry?.skipped;
  return {
    chore, occ, eid: entryId(chore, occ), done, doneBys: doneBysOf(entry),
    assignees: currentAssignees(chore, entry).filter(id => members[id]), // 成員被移除後，家事回到待認領
    early: occ > today,
    snoozed, skipped, off: snoozed || skipped, // off：今天不用做
    overdue: done ? 0 : Math.max(0, daysBetween(occ, today)),
  };
};

// 做完或跳過的留到當天結束，才能復原
export function todayItems(chores, entries, members, today) {
  return Object.values(chores).flatMap(chore => {
    const out = [], cur = currentOcc(chore, today), next = nextOcc(chore, today);
    const add = (occ, e) => { if (!(e?.skipped || e?.done) || e.date === today) out.push(item(chore, occ, e, members, today)); };
    if (cur) add(cur, entries[entryId(chore, cur)]);
    if (next && entries[entryId(chore, next)]?.early) add(next, entries[entryId(chore, next)]);
    return out;
  }).sort((a, b) => b.overdue - a.overdue || (a.chore.createdAt || 0) - (b.chore.createdAt || 0));
}

// 可以提前做的家事：下一次排定日還沒到，而且這一次已經做完或跳過
export function upcoming(chores, entries, members, today) {
  return Object.values(chores).flatMap(chore => {
    const cur = currentOcc(chore, today), next = nextOcc(chore, today);
    if (!next || (cur && !entries[entryId(chore, cur)]?.done && !entries[entryId(chore, cur)]?.skipped)) return [];
    const e = entries[entryId(chore, next)];
    return e?.done || e?.early ? [] : [item(chore, next, e, members, today)];
  }).sort((a, b) => a.occ < b.occ ? -1 : a.occ > b.occ ? 1 : 0);
}

// 日曆某一天的家事。過去只列完成的（家事可能事後才新增或改過，不能回推當天沒做什麼）；未來列預定的
export function dayItems(chores, entries, members, key, today) {
  if (key < today) return Object.values(entries).filter(e => e.done && e.date === key)
    .sort((a, b) => (a.doneAt || 0) - (b.doneAt || 0))
    .map(e => ({ eid: e.id, chore: chores[e.choreId] || { id: e.choreId, title: '已刪除的家事' }, done: true, doneBys: doneBysOf(e), assignees: assigneesOf(e), overdue: 0 }));
  if (key === today) return todayItems(chores, entries, members, today);
  // 今天延後的家事，明天會再出現（明天本來就有排的不重複列）
  const moved = key !== tomorrowOf(today) ? [] : todayItems(chores, entries, members, today)
    .filter(i => i.snoozed && !i.skipped && !isOn(i.chore, key)).map(i => item(i.chore, i.occ, entries[i.eid], members, key));
  return Object.values(chores).filter(c => isOn(c, key)).map(c => [c, entries[entryId(c, key)]])
    .filter(([, e]) => !e?.done && !e?.early && !e?.skipped).map(([c, e]) => item(c, key, e, members, key)).concat(moved)
    .sort((a, b) => (a.chore.createdAt || 0) - (b.chore.createdAt || 0));
}

/* ---------- 紀錄 ---------- */
// 完成的紀錄，日期從 from（含）到 until（不含）
const doneIn = (entries, from, until = '9999') => Object.values(entries).filter(e => e.done && e.date >= from && e.date < until);
const tally = keys => { const n = {}; for (const k of keys) n[k] = (n[k] || 0) + 1; return n; };
// 每位家人做了幾件；一起做的每人各算一件
export const memberCounts = (entries, from, until) => tally(doneIn(entries, from, until).flatMap(doneBysOf));
// 某位家人每項家事各做了幾次，多的在前：[[choreId, 次數], …]
export const choreCounts = (entries, member, from, until) =>
  Object.entries(tally(doneIn(entries, from, until).filter(e => doneBysOf(e).includes(member)).map(e => e.choreId))).sort((a, b) => b[1] - a[1]);
// 某項家事：上次完成的紀錄、這週和這個月各做了幾次（一起做算一次）
export function choreStats(entries, choreId, today) {
  const list = Object.values(entries).filter(e => e.done && e.choreId === choreId)
    .sort((a, b) => a.date < b.date ? 1 : a.date > b.date ? -1 : (b.doneAt || 0) - (a.doneAt || 0));
  const d = parseKey(today), since = k => list.filter(e => e.date >= k).length;
  return { last: list[0] || null, week: since(weekStart(d)), month: since(monthStart(d)) };
}
// 某項家事在某個月裡哪幾天做過、各是誰做的：{ '2026-12-05': [id, …] }
export function doneDays(entries, choreId, month) {
  const out = {};
  for (const e of doneIn(entries, month, addMonths(month, 1))) if (e.choreId === choreId) out[e.date] = [...new Set([...(out[e.date] || []), ...doneBysOf(e)])];
  return out;
}
// 按頻率分區：每天、每週、每月、每 2 個月…每一年、只有一次
export function byFreq(chores) {
  const key = c => c.repeat === 'daily' ? 0 : c.repeat === 'weekly' ? 1 : c.repeat === 'monthly' ? 1 + everyOf(c) : 99;
  const title = k => k === 0 ? '每天' : k === 1 ? '每週' : k === 99 ? '只有一次' : everyText(k - 1);
  return [...new Set(chores.map(key))].sort((a, b) => a - b).map(k => [title(k), chores.filter(c => key(c) === k)]);
}

const ALPHA = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
export const newCode = () => {
  let out = '';
  while (out.length < 12) for (const b of crypto.getRandomValues(new Uint8Array(24))) if (b < 248 && out.length < 12) out += ALPHA[b % 31];
  return out;
};
export const cleanCode = s => (s.includes('#join=') ? s.split('#join=')[1] : s).toUpperCase().replace(/[^A-Z0-9]/g, '');
export const showCode = c => c.match(/.{1,4}/g).join('-');
