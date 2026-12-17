// Runs only on an explicit Sync. Never copy the portal's credentials into native storage.
const origin = "https://hebgydxwh.mp.sinojy.cn";
const fail = state => JSON.stringify({state});
if (location.origin !== origin) return fail("origin");

function pages() {
  const list = [window];
  for (const frame of document.querySelectorAll("iframe")) {
    try {
      const w = frame.contentWindow;
      if (w && w.location.origin === origin) list.push(w);
    } catch {} // Skip cross-origin frames, including the CAS login frame.
  }
  return list;
}

function account() {
  let state = "waiting";
  for (const w of pages()) {
    try {
      const raw = w.sessionStorage.getItem("userBaseInfo");
      if (!raw) continue;
      const u = JSON.parse(raw);
      if (!u?.userInfoId) continue;
      state = "incomplete";
      const id = String(u.userInfoId).trim();
      if (!/^[1-9]\d{0,19}$/.test(id)) continue;
      if (typeof u.userInfoId === "number" && !Number.isSafeInteger(u.userInfoId)) continue;
      const student = [u.payUserNO, u.userNumber, u.payUserNo]
        .map(x => String(x ?? "").trim()).find(s => /^[A-Za-z0-9]{5,24}$/.test(s));
      if (student) return {state:"ready", student, id};
    } catch {}
  }
  const text = document.body?.innerText || "";
  if (text.includes("忘记密码") && text.includes("还没有账号")) state = "login";
  return {state};
}

const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
if (options.action === "prepare") {
  // The SPA can paint its home page before it has populated userBaseInfo.
  for (let i = 0; i <= 15; i++) {
    const user = account();
    if (user.state === "ready" || i === 15) return JSON.stringify(user);
    await delay(350);
  }
}
const sameAccount = () => {
  const now = account();
  return location.origin === origin && now.state === "ready" &&
    now.id === options.id && now.student === options.student;
};
if (!sameAccount()) return fail("changed");
if (options.action === "verify") return JSON.stringify({state:"verified"});
if (options.action !== "sync") return fail("origin");

// The Android client uses the payment SPA's own request helper. Resolve only
// its already loaded exports. Do not replace page functions or read headers.
function portalPost(w) {
  try {
    if (w.location.origin !== origin) return;
    const chunks = w["webpackJsonpnew-react"];
    if (!chunks || typeof chunks.push !== "function" || chunks.push === w.Array.prototype.push) return;
    let post;
    const key = "hxg_wallet_" + Date.now() + "_" + Math.random().toString(36).slice(2);
    chunks.push([[key], {[key]: (_module, _exports, runtime) => {
      for (const [id, entry] of Object.entries(runtime.c || {})) {
        if (typeof runtime.m?.[id] !== "function" ||
            !String(runtime.m[id]).includes("requestSiteDomain")) continue;
        if (typeof entry.exports?.b === "function") {
          post = entry.exports.b;
          break;
        }
      }
    }}, [[key]]]);
    return post;
  } catch {}
}

let post;
for (let attempt = 0; attempt < 3 && !post; attempt++) {
  if (attempt) await delay(750);
  if (!sameAccount()) return fail("changed");
  for (const w of pages()) {
    post = portalPost(w);
    if (post) break;
  }
}
if (!post) return fail("client");

const out = {state:"ok", student:options.student, balances:{}, bills:{}};
let failure = "unavailable";
let refused = false;
const deadline = Date.now() + 12000;
async function query(path, fields) {
  if (refused || !sameAccount()) return;
  const remaining = deadline - Date.now();
  if (remaining <= 0) { failure = "timeout"; return; }
  let timer;
  try {
    const timeout = new Promise(resolve => {
      timer = setTimeout(() => { failure = "timeout"; resolve(null); }, remaining);
    });
    const response = await Promise.race([post(origin + "/api/" + path, fields), timeout]);
    const body = response?.data ?? response;
    if ([401,403].includes(response?.status) || String(body?.code) === "40310001") refused = true;
    return body;
  } catch (e) {
    if ([401,403].includes(e?.response?.status) || String(e?.response?.data?.code) === "40310001") refused = true;
    else if (failure !== "timeout") failure = "network";
  } finally { clearTimeout(timer); }
}
async function device(key, service, number, field) {
  const userInfoId = Number.isSafeInteger(+options.id) ? +options.id : options.id;
  const r = await query("rechargeMobileService/selectAndCheckOrder",
    {merchantId:111399, userInfoId, rechMerMapId:service, custRechNo:number});
  if (String(r?.code) !== "30300000") return;
  const infos = r.datajson?.deviceInfo?.[0]?.infos;
  const value = Array.isArray(infos) && infos.find(x => x?.key === field)?.keyValue;
  if (typeof value === "string" || typeof value === "number") out.balances[key] = String(value);
}
async function bills(type) {
  const r = await query("queryBill", {bill_type:type,userNumber:null,userId:null,condition:null});
  if (r?.code !== "S" || !Array.isArray(r.bill_list)) return;
  out.bills[type] = r.bill_list.filter(Boolean).slice(0,100).map(b => ({
    title:String(b.item_name || b.expenses_item_name || b.merchant_name || "校园账单").slice(0,80),
    period:String(b.period_name || "").slice(0,48),
    amount:String(b.bill_amount ?? b.bill_receivable_amount ?? "")
  }));
}
async function utilities() {
  const room = options.room;
  if (!room || !/^\d{1,2}[A-Z]?#\d{2,5}[A-Z]?$/.test(room)) return;
  if (options.electricity) await device("power",337,room,"nMoney");
  if (options.hotWater) await device("hot",392,room+"水","nMoney");
}
await Promise.all([device("card",184,options.student,"money"),bills(1),bills(2),bills(3),utilities()]);
if (refused) return fail("refused");
if (!sameAccount()) return fail("changed");
if (!Object.keys(out.balances).length && !Object.keys(out.bills).length) return fail(failure);
return JSON.stringify(out);
