"""Exercise production parsers without accounts, network access or files from the device."""
import subprocess, tempfile
from pathlib import Path
base = Path(__file__).resolve().parents[1]
source = base / "HaXiaoGong"
def piece(filename, a, b=""):
    text = (source / filename).read_text()
    i = text.index(a)
    return text[i:text.index(b,i) if b else None] + "\n"

code = "import Foundation\nimport CryptoKit\n"
code += piece("HaXiaoGongApp.swift","typealias CampusJSON","final class SameOriginRedirect")
code += piece("CampusFinance.swift","enum WalletKind","@MainActor")
code += piece("CampusWater.swift","struct WaterCharge","@MainActor")
code += piece("Campus.swift","struct CampusTable","enum CampusFiles")
code += piece("CampusStudy.swift","struct StudyRoom:","struct StudyRoomList")
code += (base/"CampusWidget/CampusWidgetStore.swift").read_text().split("enum CampusWidgetStore")[0].replace("import WidgetKit","")
code += "enum CampusFiles { static var snapshots: URL { FileManager.default.temporaryDirectory } }\n"
code += piece("CampusStudy.swift","enum StudyClock","private struct BlockSettings")
code += r'''
precondition(Cash.cents("￥12.345元") == 1235 && Cash.cents("0") == 0)
precondition(Cash.cents("-5.2") == -520 && Cash.cents("异常") == nil && Cash.cents("") == nil)
precondition(Cash.room("15#101") == "15#101" && Cash.room("15a#101") == "15A#101" && Cash.room("123") == nil)
var data = WalletData()
data.changeRoom("15#101",power:true,hot:false)
var payload:CampusJSON = ["student":"demoA","balances":["card":"2.60","power":"3.20"],"bills":["1":[["title":"电费","amount":"0"]],"2":[],"3":[]]]
let missing = try data.accept(payload,net:["accountFee":"0"])
precondition(missing.isEmpty && data.current[.card]?.cents == 260 && data.current[.net]?.cents == 0)
precondition(data.current[.power]?.cents == 320 && data.bills["1"]?.first?.amount == 0)
_ = try data.accept(["student":"demoA"],net:nil)
precondition(data.current[.power]?.cents == 320 && data.bills["1"]?.count == 1)
precondition(data.roomForQuery(student:"demoA") == "15#101" && data.roomForQuery(student:"demoB").isEmpty)
precondition(PaymentPortal.permits(URL(string:"https://hebgydxwh.mp.sinojy.cn/")))
for url in ["http://hebgydxwh.mp.sinojy.cn","https://hebgydxwh.mp.sinojy.cn.invalid","https://hebgydxwh.mp.sinojy.cn:8443"] {
    precondition(!PaymentPortal.permits(URL(string:url)))
}
precondition(PaymentPortal.error("client").localizedDescription != PaymentPortal.error("login").localizedDescription)
data.changeRoom("14#201",power:true,hot:true)
precondition(data.current[.power] == nil && data.history[.power] == nil)
_ = try data.accept(["student":"demoB"],net:nil)
precondition(data.current[.card] == nil && data.room.isEmpty && data.bills.isEmpty)
do { _ = try data.accept(["student":"bad&account"],net:nil); fatalError() } catch {}
let encoded = try JSONEncoder().encode(data)
precondition(!String(decoding:encoded,as:UTF8.self).contains("demoB"))
let m = WaterCharge.read(["CreateDate":"2026-05-16T10:32:55+08:00","TradeAmount":"0.30","TradeType":["Name":"消费"]])!
let n = WaterCharge.read(["CreateDate":"2026-05-15 03:02:00","TradeAmount":10,"TradeType":["Name":"充值"]])!
precondition(m.cents == -30 && n.cents == 1000 && WaterCharge.expenses([m,n]).first?.cents == 30)
let points = WaterCharge.history([m,n],current:.init(time:m.time.addingTimeInterval(100),cents:970))
precondition(points.first?.cents == 0 && points.last?.cents == 970)
print("PASS amounts, dorm changes, partial failure, owner isolation, bills, transactions, monthly spending")
let header = ["rooms-v1","一","二","三","四","五","六","日","主楼","1"]
var row = ["B-302"] + Array(repeating:"0",count:42);row[1]="1"
let room = StudyRoom.read([CampusTable(id:0,rows:[header,row])])!.first!
precondition(!room.free(day:0,period:0) && room.free(day:1,period:0) && !room.free(day:0,period:-1))
precondition(room.floor == "3 楼" && !room.free(day:7,period:0))
precondition(StudyRoom.read([CampusTable(id:1,rows:[header,["x"]])]) == nil)
let lessons = StudyClock.schedule(rows:[["1,2","课一","","","","","",""]],week:m.time,blocks:StudyClock.defaults)
precondition(lessons.count == 1 && StudyClock.weekday(lessons[0].time) == 0)
let style = CampusWidgetStyle()
precondition(style.upcoming(lessons,at:lessons[0].time.addingTimeInterval(100)).count == 1)
precondition(style.upcoming(lessons,at:lessons[0].time.addingTimeInterval(7000)).isEmpty)
print("PASS classroom occupancy, malformed grids, weekly timetable, in-progress and expired events")
'''
with tempfile.TemporaryDirectory() as temp:
    path = Path(temp)
    (path/"model.swift").write_text(code)
    subprocess.run(["swift","-module-cache-path",str(path/"cache"),str(path/"model.swift")],check=True)
subprocess.run(["node",str(base/"Tests/web.js")],check=True)
