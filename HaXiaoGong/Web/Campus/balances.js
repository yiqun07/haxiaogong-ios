// Called once when the user taps Sync on the signed-in campus payment page.
if (location.origin !== 'https://hebgydxwh.mp.sinojy.cn') return null;
const windows = [window];
for (const frame of document.querySelectorAll("iframe")) {
  try {
    if (frame.contentWindow.location.origin === location.origin) windows.push(frame.contentWindow);
  } catch {}
}
function identity() {
  for (const w of windows) {
    try {
      const u = JSON.parse(w.sessionStorage.getItem("userBaseInfo"));
      const no = String(u.payUserNO || u.userNumber || "").trim();
      if (/^[A-Za-z0-9]{5,24}$/.test(no) && Number.isSafeInteger(+u.userInfoId) && +u.userInfoId > 0)
        return {no, id: +u.userInfoId};
    } catch {}
  }
}
const user = identity();
if (!user) return null;
const out = {student:user.no, balances:{}, bills:{}};
async function query(path, fields) {
  const timeout = new AbortController();
  const timer = setTimeout(() => timeout.abort(), 9000);
  try {
    const r = await fetch('/api/' + path, {method:"POST", redirect:"error", credentials:"same-origin",
      cache:"no-store", signal:timeout.signal, headers:{"Content-Type":"application/json"},
      body:JSON.stringify(fields)});
    if (r.ok) return await r.json();
  } catch {} finally { clearTimeout(timer); }
}
async function device(key, service, number, field) {
  const r = await query('rechargeMobileService/selectAndCheckOrder',
    {merchantId:111399, userInfoId:user.id, rechMerMapId:service, custRechNo:number});
  if (String(r?.code) === '40310001') out.expired = true;
  if (String(r?.code) !== '30300000') return;
  const infos = r.datajson?.deviceInfo?.[0]?.infos;
  const value = Array.isArray(infos) && infos.find(x => x?.key === field)?.keyValue;
  if (typeof value === 'string' || typeof value === 'number') out.balances[key] = String(value);
}
async function bills(type) {
  const r = await query("queryBill", {bill_type:type,userNumber:null,userId:null,condition:null});
  if (r?.code !== 'S' || !Array.isArray(r.bill_list)) return;
  out.bills[type] = r.bill_list.filter(Boolean).slice(0,100).map(b => ({
    title:String(b.item_name || b.expenses_item_name || b.merchant_name || '校园账单').slice(0,80),
    period:String(b.period_name || '').slice(0,48),
    amount:String(b.bill_amount ?? b.bill_receivable_amount ?? '')
  }));
}
await Promise.all([device("card",184,user.no,"money"),bills(1),bills(2),bills(3)]);
if (room && /^\d{1,2}[A-Z]?#\d{2,5}[A-Z]?$/.test(room) && !out.expired) {
  if (electricity) await device("power",337,room,"nMoney");
  if (hotWater) await device("hot",392,room+"水","nMoney");
}
if (out.expired || identity()?.no !== user.no) return null;
return JSON.stringify(out);
