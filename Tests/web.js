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
  const pay = new AsyncFunction("location","window","document","fetch","room","electricity","hotWater",read("balances"));
  let calls = 0, signedIn=false;
  const identity = {sessionStorage:{getItem:()=>signedIn ? JSON.stringify({payUserNO:"demouser",userInfoId:1}):null}};
  const fetchMock = async (url,opts)=>{
    calls++;
    const body = JSON.parse(opts.body);
    assert.equal(opts.credentials,"same-origin");
    const result = url === "/api/queryBill" ? {code:"S",bill_list:[{item_name:"书本",bill_amount:0}]} :
       {code:"30300000",datajson:{deviceInfo:[{infos:[{key:body.rechMerMapId===184?"money":"nMoney",keyValue:0}]}]}};
    return {ok:true,json:async()=>result};
  };
  const run = origin=>pay({origin},identity,doc,fetchMock,"14#301",true,true);
  const host="https://hebgydxwh.mp.sinojy.cn";
  assert.equal(await run(host),null);
  signedIn=true;
  assert.equal(await run(host+".invalid"),null);
  assert.equal(calls,0);
  const snapshot=JSON.parse(await run(host));
  assert.equal(calls,6);
  assert.deepEqual(snapshot.balances,{card:"0",power:"0",hot:"0"});
  assert.equal(snapshot.bills[1][0].amount,"0");
  console.log("PASS page origin and login checks, utilities, zero amounts, room icons and incomplete grids");
}
check().catch(e=>{console.error(e);process.exitCode=1});
