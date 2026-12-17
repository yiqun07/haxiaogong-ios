const fs = require("node:fs"), assert = require("node:assert/strict");
const read = n=>fs.readFileSync(__dirname+"/../HaXiaoGong/Web/Campus/"+n+".js","utf8");
const AsyncFunction = (async()=>{}).constructor;
async function check() {
  const location={hostname:"jwts.hitwh.edu.cn",origin:"https://jwts.hitwh.edu.cn",pathname:"/kjscx/queryKjs"};
  const cell = (textContent="",flag=false,colSpan=1)=>({textContent,querySelector:()=>flag,rowSpan:1,colSpan});
  const table={rows:[
    {cells:[cell(),...Array.from("一二三四五六日",d=>cell("星期"+d,false,6))]},
    {cells:[cell("场地"),...Array.from({length:42},(_,i)=>cell([1,3,5,7,9,11][i%6]+","+[2,4,6,8,10,12][i%6]))]},
    {cells:[cell("B-301"),cell("",true),cell("课程"),cell("—"),cell("-"),...Array.from({length:38},()=>cell())]}
  ]};
  const doc={location,querySelector:()=>null,querySelectorAll:s=>s==="table"?[table]:[]};
  const rooms = new Function("document","location",read("rooms"));
  assert.deepEqual(rooms(doc,location)[1].slice(1,6),["1","1","0","0","0"]);
  table.rows[2].cells.pop();
  assert.equal(rooms(doc,location),null);
  const pay = new AsyncFunction("location","window","document","options","setTimeout",read("balances"));
  const host="https://hebgydxwh.mp.sinojy.cn";
  const identity={userNumber:"demoA", userInfoId:17};
  let user=null, ticks=0, calls=[], mode="ok", frames=[], onWait=()=>{};
  const page={location:{origin:host},Array,sessionStorage:{getItem:key=>{
    assert.equal(key,"userBaseInfo");
    return JSON.stringify(user);
  }}};
  const document={body:{innerText:"校园服务 购物车 我的"},querySelectorAll:s=>s==="iframe"?frames:[]};
  async function officialPost(url, body) {
    calls.push([url,body]);
    if (mode==="timeout") return new Promise(()=>{});
    if (mode==="network") throw Error("offline");
    if (mode==="denied") throw {response:{status:401}};
    if (mode==="expired") return {data:{code:"40310001"}};
    if (mode==="unknown") return {data:{code:"error"}};
    if (url.endsWith("/queryBill")) return {code:"S",bill_list:[{item_name:"书本",bill_amount:0}]};
    if (mode==="partial") throw Error("missing");
    if (mode==="switch") user={...identity,userInfoId:27};
    return {data:{code:"30300000",datajson:{deviceInfo:[{
      infos:[{key:body.rechMerMapId===184?"money":"nMoney",keyValue:0}]
    }]}}};
  }
  // Model only the payment page's loaded request client. There is no HTTP transport here.
  const chunks={push:([,factories,[[name]]])=>factories[name]({}, {}, {
    c:{portal:{exports:{b:officialPost}}},m:{portal:function(){return "requestSiteDomain";}}
  })};
  const run = async (action, args={}, origin=host)=>{
    const timer=(cb,ms)=>ms>1000? setTimeout(cb,10) : (ticks++,onWait(),cb());
    return JSON.parse(await pay({origin},page,document,{action,...args},timer));
  };
  const input={student:"demoA",id:"17",room:"14#301",electricity:true,hotWater:true};
  assert.equal((await run("prepare")).state,"waiting");
  document.body.innerText="还没有账号 忘记密码";
  assert.equal((await run("prepare")).state,"login");
  document.body.innerText="";
  user={userInfoId:1};
  assert.equal((await run("prepare")).state,"incomplete");
  user=null;
  ticks=0;
  onWait=()=>{ if (ticks===3) user={...identity,payUserNO:"  "}; };
  assert.deepEqual(await run("prepare"),{state:"ready",student:"demoA",id:"17"});
  assert.equal(ticks,3);
  onWait=()=>{};
  assert.equal((await run("sync",input,host+".invalid")).state,"origin");
  assert.equal((await run("sync",input)).state,"client");
  assert.equal(calls.length,0);
  const frame={...page,"webpackJsonpnew-react":chunks};
  frames=[{get contentWindow(){throw Error("cross origin");}},{contentWindow:frame}];
  const snapshot=await run("sync",input);
  assert.equal(calls.length,6);
  assert.equal(snapshot.state,"ok");
  assert.deepEqual(snapshot.balances,{card:"0",power:"0",hot:"0"});
  assert.equal(snapshot.bills[1][0].amount,"0");
  assert.deepEqual(calls.map(([,b])=>b.custRechNo).filter(Boolean),["demoA","14#301","14#301水"]);
  assert.ok(calls.every(([url])=>[host+"/api/queryBill",host+"/api/rechargeMobileService/selectAndCheckOrder"].includes(url)));
  assert.equal(calls[0][1].userInfoId,17);
  assert.equal((await run("verify",input)).state,"verified");
  for(const [scenario,expected] of Object.entries({expired:"refused",denied:"refused",unknown:"unavailable",
      partial:"ok",timeout:"timeout",network:"network",switch:"changed"})){
    mode=scenario;
    const result=await run("sync",input);
    assert.equal(result.state,expected,mode);
    if (mode==="partial") assert.deepEqual(result.balances,{});
    if (expected!=="ok") assert.deepEqual(Object.keys(result),["state"]);
  }
  assert.equal((await run("verify",input)).state,"changed");
  mode="ok"; calls=[];
  assert.equal((await run("sync",input)).state,"changed");
  assert.equal(calls.length,0);
  user={payUserNO:"demoA",userInfoId:"9876543210987654321"};
  assert.equal((await run("prepare")).id,user.userInfoId);
  assert.equal((await run("sync",{...input,id:user.userInfoId,room:""})).state,"ok");
  assert.equal(calls.length,4);
  assert.equal(calls[0][1].userInfoId,user.userInfoId);
  console.log("PASS delayed session, frame client, zero, partial, auth, timeout, account changes, origin, room icons");
}
check().catch(e=>{console.error(e);process.exitCode=1});
