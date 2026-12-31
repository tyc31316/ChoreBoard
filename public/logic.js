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

// 一次性家事只有一筆紀錄；重複家事每個排定日一筆（occ 是排定日，不一定是實際做的那天）
export const entryId = (chore, occ) => chore.repeat === 'once' ? chore.id : `${chore.id}_${occ}`;
// 負責人和完成的人都可以有好幾位；舊資料只有單一的 assignee／doneBy
export const assigneesOf = x => x?.assignees ?? (x?.assignee ? [x.assignee] : []);
export const doneBysOf = e => e?.doneBys ?? (e?.doneBy ? [e.doneBy] : []);
export const currentAssignees = (chore, entry) => assigneesOf(entry || chore);

const addDays = (key, n) => { const d = parseKey(key); return dateKey(new Date(d.getFullYear(), d.getMonth(), d.getDate() + n)); };
export const isOn = (c, key) => c.repeat === 'daily' || (c.repeat === 'weekly' ? (c.days || []).includes(parseKey(key).getDay())
  : c.repeat === 'monthly' ? isMonthDay(c.monthDay, key) : c.date === key);
// 新增或改過時間的家事從那天起算，之前的日子不算漏做
const startOf = c => c.since || (c.createdAt ? dateKey(new Date(c.createdAt)) : '');

// 最近一次排定日（含今天）。每週、每月沒做完會一直留到下一次排定日；每天的不累積
export function currentOcc(c, today) {
  if (c.repeat === 'daily') return today;
  if (c.repeat === 'once') return c.date <= today ? c.date : null;
  for (let i = 0, k = today; i <= 31 && k >= startOf(c); i++, k = addDays(k, -1)) if (isOn(c, k)) return k;
  return null;
}
export function nextOcc(c, today) {
  if (c.repeat === 'daily') return null;
  if (c.repeat === 'once') return c.date > today ? c.date : null;
  for (let i = 1; i <= 31; i++) { const k = addDays(today, i); if (isOn(c, k)) return k; }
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
export const FREQ = [['daily', '每天'], ['weekly', '每週'], ['monthly', '每月'], ['once', '只有一次']];
export const byFreq = chores => FREQ.map(([k, t]) => [t, chores.filter(c => c.repeat === k)]).filter(([, l]) => l.length);

const ALPHA = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
export const newCode = () => {
  let out = '';
  while (out.length < 12) for (const b of crypto.getRandomValues(new Uint8Array(24))) if (b < 248 && out.length < 12) out += ALPHA[b % 31];
  return out;
};
export const cleanCode = s => (s.includes('#join=') ? s.split('#join=')[1] : s).toUpperCase().replace(/[^A-Z0-9]/g, '');
export const showCode = c => c.match(/.{1,4}/g).join('-');
