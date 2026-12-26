"""No accounts, network, pasteboard or device data. Test Android-format exports independently in Python."""
from pathlib import Path
import base64, json, subprocess, tempfile, zlib

base = Path(__file__).resolve().parents[1]
src = base/"HaXiaoGong"
def piece(file, a, b):
    s = (src/file).read_text()
    i = s.index(a)
    return s[i:s.index(b,i)] + "\n"

def raw(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()
def packed(o):
    c = zlib.compressobj(level=9,wbits=-15)
    return raw(c.compress(json.dumps(o, ensure_ascii=False).encode())+c.flush())
def decode(s):
    return base64.urlsafe_b64decode(s+"="*(-len(s)%4))

bits = bytearray(105)
bits[0], bits[-1] = 1, 128
fixtures = [
    "转发 HXG1:"+packed({"n":"乙","t":"冬季","b":raw(bits)})+"，仅空课",
    "HXG2:"+packed({"n":"甲","t":"冬季","c":[["代数","A201",2,2,3,5],["物理","B",7,5,5,524288]]}),
    "HXG1:"+packed({"b":"AA"}),
    "HXG2:"+packed({"c":[["X","",0,1,2,1]]}),
    "HXG2:"+packed({"c":[["X","",5,0,6,1]]}),
    "HXG1:"+packed({"b":raw(bits),"t":"0"*300000}),
    "HXG1:"+"x"*8200, "损坏", "HXG2:eA", "HXG2:"+packed({"c":[]})]
code = "import Foundation\n"
code += piece("HaXiaoGongApp.swift","enum CampusError","final class SameOriginRedirect")
code += "enum CampusFiles { static var snapshots: URL { FileManager.default.temporaryDirectory } }\n"
code += (base/"CampusWidget/CampusWidgetStore.swift").read_text().split("enum CampusWidgetStore")[0].replace("import WidgetKit","")
code += piece("CampusStudy.swift","enum StudyClock","private struct BlockSettings")
code += (src/"SharedSchedule.swift").read_text() + "\n" + (src/"FocusEngine.swift").read_text() + "\n"
code += r'''
let examples = try JSONDecoder().decode([String].self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
let a = try SharedSchedule.parse(examples[0])
let b = try SharedSchedule.parse(examples[1])
precondition(a.status(week:1,day:1,slot:0) == true && a.status(week:20,day:7,slot:5) == true)
precondition(a.status(week:1,day:1,slot:1) == false)
precondition(b.status(week:1,day:2,slot:2) == true && b.status(week:3,day:2,slot:3) == true)
precondition(b.status(week:2,day:2,slot:2) == false && b.status(week:20,day:7,slot:5) == true)
precondition(b.detail(1,2,3).contains("A201"))
for x in examples.dropFirst(2) { precondition((try? SharedSchedule.parse(x)) == nil) }
print(try b.code(full:false,name:"甲"))
print(try b.code(full:true,name:"甲"))
let anchor = StudyClock.monday(Date(timeIntervalSince1970:1787745600))
let rows = [["1,2","课程名 A302","","","","","",""]]
let courses = StudyClock.schedule(rows:rows,week:anchor,blocks:StudyClock.defaults)
let mine = SharedSchedule.local(courses:courses,semester:anchor,blocks:StudyClock.defaults)!
let copy = try SharedSchedule.parse(mine.code(full:false,name:"同学"))
precondition(copy.status(week:1,day:1,slot:0) == true && copy.status(week:2,day:1,slot:0) == nil)
precondition(copy.lessons.isEmpty && mine.weekList == [1])
let week2 = atWeeks(anchor: anchor, weeks: 1)
func atWeeks(anchor:Date, weeks:Int)->Date { anchor.addingTimeInterval(TimeInterval(weeks*604800)) }
let next = StudyClock.schedule(rows:rows,week:week2,blocks:StudyClock.defaults)
let merged = StudyClock.merging(courses,with:next,week:week2)
precondition(merged.count == 2 && StudyClock.merging(merged,with:next,week:week2).count == 2)
precondition(SharedSchedule.local(courses:merged,semester:anchor,blocks:StudyClock.defaults)?.weekList == [1,2])
let examStart = StudyClock.start(StudyClock.defaults,0,date:anchor)!
let examEnd = CampusWidgetEvent.endTime(in:" — 10:00 第一教学楼", start:examStart, calendar:StudyClock.calendar)
precondition(examEnd?.timeIntervalSince(examStart) == 7200)
precondition(CampusWidgetEvent.endTime(in:"-7:30",start:examStart,calendar:StudyClock.calendar) == nil)
let oldStyle = try JSONDecoder().decode(CampusWidgetStyle.self,from: Data(#"{"title":"旧方案","layout":0,"color":1,"content":1,"theme":2,"opacity":0.25,"days":7,"serif":true}"#.utf8))
precondition(oldStyle.title == "旧方案" && oldStyle.usesLightText == true && oldStyle.backgroundAlpha == nil)
let exam = CampusWidgetEvent(id:UUID(),name:"考试",time:examStart,end:examEnd)
precondition(oldStyle.upcoming([exam],at:examStart.addingTimeInterval(60)).count == 1 && oldStyle.upcoming([exam],at:examEnd!).isEmpty)
print("PASS per-week replacement, legacy widget settings, end of exam and active event filtering")
print("PASS HXG1/2, multi-slot courses, privacy, week 1/20, unknown weeks and invalid input")
func at(_ seconds:Int)->Date { anchor.addingTimeInterval(Double(seconds)) }
var f = FocusEngine()
f.plan = FocusPlan(minutes:2,rest:1,rounds:3,alerts:true)
f.start(at:anchor)
precondition(f.run!.notifications().map{$0.0} == [at(120),at(180),at(300),at(360),at(480)])
precondition(f.run!.finish == at(480))
f.pauseOrResume(at(40)); f.sync(at(1200))
precondition(f.run!.elapsed(at(1200)) == 40 && f.history.isEmpty && f.run!.notifications().isEmpty)
f.pauseOrResume(at(1240)); f.sync(at(1325))
precondition(f.run!.resting && f.run!.finish == at(1680))
f.skipRest(at(1330))
precondition(f.run!.round == 2 && !f.run!.resting && f.run!.finish == at(1630))
var restored = try JSONDecoder().decode(FocusEngine.self,from:JSONEncoder().encode(f))
restored.sync(at(2000));restored.sync(at(2010))
precondition(restored.run == nil && restored.history.map{$0.seconds} == [120,120,120])
precondition(restored.history.map{$0.end} == [at(1630),at(1450),at(1320)])
precondition(restored.records(from:anchor,through:anchor).count == 3)
f = FocusEngine()
f.plan.stopwatch = true
f.start(at:anchor); f.stop(at(59)); precondition(f.history.isEmpty)
f.start(at:anchor); f.pauseOrResume(at(35)); f.pauseOrResume(at(70)); f.stop(at(103))
precondition(f.history.map{$0.seconds} == [68])
print("PASS phase notifications, pause, resume, late wake, skip, recovery, deduplication, stopwatch and statistics")
'''
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)/"study.swift"
    path.write_text(code)
    examples = path.with_suffix(".json")
    examples.write_text(json.dumps(fixtures))
    result = subprocess.check_output(["swift","-module-cache-path",str(path.parent/"cache"),str(path),str(examples)],text=True).splitlines()
    h1,h2 = [json.loads(zlib.decompress(decode(line[5:]),-15)) for line in result[:2]]
    assert 'c' not in h1 and len(decode(h1["b"]))==105
    assert int.from_bytes(decode(h1["b"]),"little")==sum(1<<n for n in [8,9,92,93,839])
    assert h2["c"] == [["代数","A201",2,2,3,5],["物理","B",7,5,5,524288]]
    print(*result[2:],sep="\n")
    print("PASS independent raw-DEFLATE and URL-safe Base64 export checks")
