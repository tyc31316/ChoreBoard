import { firebaseConfig } from './config.js';
import { currentAssignees, monthStart, addMonths, newCode } from './logic.js';

const uid = () => newCode();
export const shared = !!firebaseConfig;
export const createStore = () => shared ? firebaseStore() : Promise.resolve(localStore());

/* ---------- 試用模式：只存在這台裝置 ---------- */
function localStore() {
  const key = c => `chores.data.${c}`;
  const load = c => JSON.parse(localStorage.getItem(key(c)) || 'null');
  let notify = () => {};
  const change = (c, fn) => { const d = load(c); fn(d); localStorage.setItem(key(c), JSON.stringify(d)); notify(); };
  return {
    async createFamily(name) {
      const code = newCode();
      localStorage.setItem(key(code), JSON.stringify({ family: { name }, members: {}, chores: {}, entries: {} }));
      return code;
    },
    async exists(code) { return !!load(code); },
    subscribe(code, cb) {
      notify = () => { const d = load(code); if (d) cb({ ...d, ready: true }); };
      const onStorage = e => { if (e.key === key(code)) notify(); };
      addEventListener('storage', onStorage);
      notify();
      return () => { removeEventListener('storage', onStorage); notify = () => {}; };
    },
    async save(code, col, id, data) { id ||= uid(); change(code, d => { d[col][id] = { ...data, id }; }); return id; },
    async remove(code, col, id) { change(code, d => { delete d[col][id]; }); },
    async claim(code, chore, id, me, date) {
      let ok = true;
      change(code, d => {
        const cur = currentAssignees(chore, d.entries[id]);
        if (d.entries[id]?.done || (!cur.includes(me) && cur.some(m => d.members[m]))) { ok = false; return; }
        d.entries[id] = entry(chore, id, date, { assignees: [me] });
      });
      return ok;
    },
  };
}

// assignee／doneBy 只放第一位，給還沒更新的手機看
export const entry = (chore, id, date, { assignees = [], doneBys = [], ...x }) => ({
  // once 的紀錄不管多久以前都會載入；隔好幾個月的家事也要，不然會忘記上次做過
  id, choreId: chore.id, once: chore.repeat === 'once' || (chore.repeat === 'monthly' && (chore.every || 1) > 1), date,
  assignees, assignee: assignees[0] ?? null, doneBys, doneBy: doneBys[0] ?? null,
  done: false, doneAt: null, early: false, snoozed: null, skipped: false, ...x,
});

/* ---------- 共用模式：Firebase 即時同步 ---------- */
async function firebaseStore() {
  const base = 'https://www.gstatic.com/firebasejs/12.6.0/';
  const [{ initializeApp }, A, F] = await Promise.all([
    import(base + 'firebase-app.js'), import(base + 'firebase-auth.js'), import(base + 'firebase-firestore.js'),
  ]);
  const app = initializeApp(firebaseConfig);
  const auth = A.getAuth(app);
  const db = F.initializeFirestore(app, {
    localCache: F.persistentLocalCache({ tabManager: F.persistentMultipleTabManager() }),
  });
  await auth.authStateReady();
  if (!auth.currentUser) await A.signInAnonymously(auth);

  const fam = c => F.doc(db, 'families', c);
  const col = (c, n) => F.collection(db, 'families', c, n);
  return {
    async createFamily(name) {
      const code = newCode();
      await F.setDoc(fam(code), { name, createdAt: Date.now() });
      return code;
    },
    async exists(code) { return (await F.getDoc(fam(code))).exists(); },
    subscribe(code, cb, onError) {
      const s = { family: null, members: null, chores: null, week: null, once: null };
      const emit = () => cb({
        family: s.family || { name: '我們家' }, members: s.members || {}, chores: s.chores || {},
        entries: { ...s.week, ...s.once },
        ready: !!(s.members && s.chores && s.week && s.once),
      });
      const rows = k => snap => { s[k] = Object.fromEntries(snap.docs.map(d => [d.id, { ...d.data(), id: d.id }])); emit(); };
      const E = col(code, 'entries');
      // 每月家事可能在上次排定日之後就提前做完，最早會落在前兩個月
      const since = addMonths(monthStart(), -2);
      const subs = [
        F.onSnapshot(fam(code), d => { if (d.exists()) { s.family = d.data(); emit(); } }, onError),
        F.onSnapshot(col(code, 'members'), rows('members'), onError),
        F.onSnapshot(col(code, 'chores'), rows('chores'), onError),
        F.onSnapshot(F.query(E, F.where('date', '>=', since)), rows('week'), onError),
        F.onSnapshot(F.query(E, F.where('once', '==', true)), rows('once'), onError),
      ];
      return () => subs.forEach(u => u());
    },
    async save(code, name, id, data) {
      id ||= uid();
      await F.setDoc(F.doc(col(code, name), id), { ...data, id });
      return id;
    },
    remove: (code, name, id) => F.deleteDoc(F.doc(col(code, name), id)),
    // 交易：兩個人同時按「我來做」時，只有先到的人成功
    claim: (code, chore, id, me, date) => F.runTransaction(db, async t => {
      const ref = F.doc(col(code, 'entries'), id);
      const snap = await t.get(ref);
      const now = snap.exists() ? snap.data() : undefined;
      const cur = currentAssignees(chore, now);
      if (now?.done) return false;
      if (!cur.includes(me)) for (const m of cur) if ((await t.get(F.doc(col(code, 'members'), m))).exists()) return false;
      t.set(ref, entry(chore, id, date, { assignees: [me] }));
      return true;
    }),
  };
}
