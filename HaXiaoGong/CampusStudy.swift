import SwiftUI
import UserNotifications

struct StudyRoom:Identifiable {
    var id:String { building+"|"+name }
    let name:String
    let building:String
    let week:String
    let occupied:[Bool]
    var floor:String {
        guard let hit = name.range(of:#"[0-9]{3,4}(?![0-9])"#,options:.regularExpression) else { return "其他区域" }
        return String(name[hit].dropLast(2)) + " 楼"
    }
    static func read(_ tables:[CampusTable]) -> [StudyRoom]? {
        guard let rows = tables.first?.rows, let first = rows.first, first.count >= 10, first.first == "rooms-v1" else { return nil }
        var list = [StudyRoom]()
        for row in rows.dropFirst() {
            guard row.count == 43, !row[0].isEmpty, row.dropFirst().allSatisfy({ $0 == "0" || $0 == "1" }) else { return nil }
            let prefix = row[0].prefix { !$0.isNumber && $0 != "-" }
            let building = first[8].isEmpty || first[8].contains("全部") || first[8].contains("选择") ? String(prefix) : first[8]
            list.append(StudyRoom(name:row[0],building:building,week:first[9],occupied:row.dropFirst().map { $0=="1" }))
        }
        return list
    }
    func free(day:Int,period:Int) -> Bool {
        guard (0..<7).contains(day),(-1..<6).contains(period),occupied.count == 42 else { return false }
        if period < 0 { return !occupied[day*6..<(day*6+6)].contains(true) }
        return !occupied[day*6+period]
    }
}

struct StudyRoomList:View {
    let rooms:[StudyRoom]
    let query:String
    @State private var day = StudyClock.weekday(Date())
    @State private var selectedFloor = ""
    init(rooms:[StudyRoom], query:String, initial:RoomSelection? = nil) {
        self.rooms = rooms
        self.query = query
        _day = State(initialValue: initial.map { $0.day - 1 } ?? StudyClock.weekday(Date()))
        _period = State(initialValue: initial?.slot ?? 0)
        _freeOnly = State(initialValue:initial != nil)
    }
    @State private var period = 0
    @State private var freeOnly = false
    @AppStorage("campus.semester") private var semester = 0.0
    @AppStorage("campus.blocks") private var blocks = StudyClock.defaults
    @State private var building = ""
    static let labels = ["1–2","3–4","5–6","7–8","9–10","11–12"]
    private var visible:[StudyRoom] {
        rooms.filter { room in
            (selectedFloor.isEmpty || room.floor == selectedFloor) && (building.isEmpty || room.building == building) && (query.isEmpty || room.name.localizedStandardContains(query))
            && (!freeOnly || room.free(day:day,period:period))
        }
    }
    var body:some View {
        Section {
            if let week = rooms.first?.week, !week.isEmpty { Text("教务查询 · 第 \(week) 周").font(.headline) }
            let buildings = Set(rooms.map(\.building)).subtracting([""]).sorted()
            if !buildings.isEmpty {
                Picker("教学楼",selection:$building) {
                    Text("全部").tag("")
                    ForEach(buildings,id:\.self) { Text($0).tag($0) }
                }
            }
            let floors = Set(rooms.filter { building.isEmpty || $0.building == building }.map(\.floor))
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            Picker("楼层",selection:$selectedFloor) {
                Text("全部楼层").tag("")
                ForEach(floors,id:\.self) { Text($0).tag($0) }
            }.onChange(of:building) { _,_ in selectedFloor = "" }
            Picker("星期",selection:$day) {
                ForEach(0..<7,id:\.self) { Text(["一","二","三","四","五","六","日"][$0]).tag($0) }
            }.pickerStyle(.segmented)
            Picker("节次",selection:$period) {
                Text("全天").tag(-1)
                ForEach(0..<6,id:\.self) { Text(Self.labels[$0]+" 节").tag($0) }
            }
            Toggle("只看空闲",isOn:$freeOnly)
            NavigationLink("节次时间设置") { BlockSettings() }
            if semester > 0, let week = rooms.first?.week, let number = Int(week), StudyClock.week(start:Date(timeIntervalSince1970:semester)) == number {
                Button("切到此刻") {
                    day = StudyClock.weekday(Date())
                    period = StudyClock.slot(blocks,now:Date()) ?? period
                    freeOnly = true
                }.disabled(StudyClock.slot(blocks,now:Date()) == nil)
            }
        } footer:{ Text("按导入周次和所选节次显示。临时占用请以现场为准。") }
        let groups = Dictionary(grouping:visible,by:\.floor)
        if visible.isEmpty { ContentUnavailableView("没有匹配的教室",systemImage:"building.2") }
        ForEach(groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending },id:\.self) { floor in
            let members = groups[floor] ?? []
            Section(floor + " · 空闲 \(members.filter { $0.free(day:day,period:period) }.count) / \(members.count)") {
                ForEach(members) { room in
                    VStack(alignment:.leading,spacing:10) {
                        let free = room.free(day:day,period:period)
                        HStack {
                            Text(room.name).font(.headline)
                            Spacer()
                            let current = semester > 0 && StudyClock.week(start:Date(timeIntervalSince1970:semester)) == Int(room.week) && day == StudyClock.weekday(Date()) && period == StudyClock.slot(blocks,now:Date())
                            Text(free ? (period < 0 ? "全天空闲" : current ? "此刻空闲" : "空闲") : "占用").foregroundStyle(free ? Color.teal : Color.secondary)
                        }
                        HStack(spacing:4) {
                            ForEach(0..<6,id:\.self) { slot in
                                let available = room.free(day:day,period:slot)
                                Text(Self.labels[slot]).font(.caption2.monospacedDigit()).minimumScaleFactor(0.6)
                                    .frame(maxWidth:.infinity).padding(.vertical,7)
                                    .background((available ? Color.teal : Color.gray).opacity(available ? 0.23 : 0.1),in:RoundedRectangle(cornerRadius:6))
                                    .overlay(RoundedRectangle(cornerRadius:6).stroke(slot == period ? Color.teal : .clear))
                                    .accessibilityLabel(Self.labels[slot]+"节"+(available ? "空闲":"占用"))
                            }
                        }
                    }.padding(.vertical,4)
                }
            }
        }
    }
}

struct WeekTable:View {
    let table:CampusTable
    let query:String
    @State private var selected = -1
    @AppStorage("campus.blocks") private var blocks = StudyClock.defaults
    @State private var monday = StudyClock.monday(Date())
    @State private var note = ""
    static func supports(_ table:CampusTable) -> Bool {
        table.rows.contains { $0.count >= 8 && ($0[1].contains("星期一") || $0[1].contains("周一")) }
    }
    var body:some View {
        let rows = Array(table.rows.drop(while:{ !($0.count >= 8 && ($0[1].contains("星期一") || $0[1].contains("周一"))) }).dropFirst())
        Section("同步本周课程到日程") {
            DatePicker("课表所在周",selection:$monday,displayedComponents:.date)
            NavigationLink("核对节次时间") { BlockSettings() }
            Text("只替换所选周，保留其他周。请先确认单双周及节次时间。").font(.caption)
            Button("保存这周到日程和小组件") {
                let courses = StudyClock.schedule(rows:rows,week:monday,blocks:blocks)
                if courses.isEmpty { note = "未识别到课程，已保留原记录。"; return }
                do {
                    try FileManager.default.createDirectory(at:CampusFiles.snapshots,withIntermediateDirectories:true)
                    let merged = StudyClock.merging(StudyClock.courses, with:courses, week:monday)
                    try JSONEncoder().encode(merged).write(to:StudyClock.file,options:[.atomic,.completeFileProtection])
                    CampusWidgetStore.updateCourses(merged)
                    note = "已保存 \(courses.count) 项安排，可前往通知与提醒设置课前提醒。"
                } catch { note = "课程保存失败。" }
            }
            if !note.isEmpty { Text(note).font(.footnote) }
        }
        Picker("视图",selection:$selected) {
            Text("全周").tag(-1)
            ForEach(0..<7,id:\.self) { Text(["一","二","三","四","五","六","日"][$0]).tag($0) }
        }.pickerStyle(.segmented)
        ForEach(0..<7,id:\.self) { day in
            if selected == -1 || selected == day {
                Section("星期"+["一","二","三","四","五","六","日"][day]) {
                    ForEach(Array(rows.enumerated()),id:\.offset) { _, row in
                        if row.count >= 8, !row[day+1].isEmpty, query.isEmpty || row[day+1].localizedStandardContains(query) {
                            HStack(alignment:.top) {
                                Text(row[0]).font(.caption.bold()).foregroundStyle(.teal)
                                Text(row[day+1]).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                            }.padding(.vertical,5)
                        }
                    }
                }
            }
        }
    }
}

struct CampusAlerts:View {
    @Environment(\.scenePhase) private var phase
    @State private var message = ""
    @State private var enabled = false
    @State private var lead = 15
    @State private var running = false
    var body:some View {
        Form {
            Section("系统通知") {
                LabeledContent("通知权限",value:enabled ? "已允许" : "未开启")
                Button("发送 5 秒测试提醒") { Task { await schedule(test:true) } }
                Link("打开系统通知设置",destination:URL(string:UIApplication.openNotificationSettingsURLString)!)
            }
            Section {
                Picker("提前提醒",selection:$lead) {
                    ForEach([5,15,30,60,1440],id:\.self) { Text($0 == 1440 ? "一天" : "\($0) 分钟").tag($0) }
                }
                Button("更新本机课程、考试与实验提醒") { Task { await schedule(test:false) } }
                Button("取消课程、考试与实验提醒",role:.destructive) { Task { await remove(); message = "已取消" } }
            } header: { Text("课程、考试与实验") } footer: { Text("按教务记录中已识别的时间设置近期提醒。课表变动后请重新同步并更新提醒。通知显示受系统权限和专注模式影响。") }
            Section { NavigationLink("个人日程与提醒") { CampusAgenda() } }
            if !message.isEmpty { Text(message).font(.footnote) }
        }.disabled(running).navigationTitle("通知与提醒")
        .task(id:phase) { await check() }
    }
    private func check() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        enabled = [.authorized,.provisional,.ephemeral].contains(s.authorizationStatus)
    }
    private func remove() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("campus.study.") }
        center.removePendingNotificationRequests(withIdentifiers:ids)
    }
    @MainActor private func schedule(test:Bool) async {
        running = true; defer { running = false }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options:[.alert,.sound]) else {
                throw CampusError.message("请先允许通知。")
            }
            await check()
            let events:[CampusWidgetEvent]
            if test { events = [CampusWidgetEvent(id:UUID(),name:"哈小工测试提醒",time:Date().addingTimeInterval(5))] }
            else {
                let found = CampusAcademic.widgetExams(CampusAcademic.exams.tables) + CampusAcademic.widgetExams(CampusAcademic.labs.tables) + StudyClock.courses
                events = Array(found.filter { $0.time.timeIntervalSinceNow > Double(lead*60) }.sorted { $0.time < $1.time }.prefix(32))
                guard !events.isEmpty else { throw CampusError.message("没有可设置的近期考试或实验，请先导入课表。") }
                await remove()
            }
            for event in events {
                let content = UNMutableNotificationContent()
                content.title = event.name; content.sound = .default
                content.body = test ? "通知功能正常" : event.time.formatted(date:.abbreviated,time:.shortened)
                let delay = test ? 5 : max(1,event.time.timeIntervalSinceNow-Double(lead*60))
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval:delay,repeats:false)
                try await center.add(UNNotificationRequest(identifier:test ? "campus.test" : "campus.study."+event.id.uuidString,content:content,trigger:trigger))
            }
            message = test ? "已安排 5 秒后提醒" : "已设置 \(events.count) 项提醒"
        } catch { message = error.campusMessage }
    }
}

enum StudyClock {
    static let defaults = "08:00,10:00,14:00,16:00,18:30,20:30"
    static let file = CampusFiles.snapshots.appending(path:"courses.json")
    static var courses:[CampusWidgetEvent] {
        guard let data = try? Data(contentsOf:file) else { return [] }
        return (try? JSONDecoder().decode([CampusWidgetEvent].self,from:data)) ?? []
    }
    static var calendar:Calendar {
        var result = Calendar(identifier:.gregorian)
        result.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        result.firstWeekday = 2
        return result
    }
    static func weekday(_ date:Date) -> Int { (calendar.component(.weekday,from:date)+5)%7 }
    static func monday(_ date:Date) -> Date {
        calendar.date(byAdding:.day,value:-weekday(date),to:calendar.startOfDay(for:date)) ?? date
    }
    static func week(start:Date) -> Int {
        (calendar.dateComponents([.day],from:monday(start),to:monday(Date())).day ?? 0)/7+1
    }
    static func start(_ blocks:String,_ index:Int,date:Date) -> Date? {
        let list = blocks.components(separatedBy:",")
        guard list.indices.contains(index) else { return nil }
        let values = list[index].split(separator:":").compactMap { Int($0) }
        guard values.count == 2, (0...23).contains(values[0]), (0...59).contains(values[1]) else { return nil }
        return calendar.date(bySettingHour:values[0],minute:values[1],second:0,of:date)
    }
    static func slot(_ blocks:String,now:Date) -> Int? {
        (0..<6).first { i in
            guard let date = start(blocks,i,date:now) else { return false }
            return (0..<6000).contains(now.timeIntervalSince(date))
        }
    }
    static func merging(_ old:[CampusWidgetEvent], with incoming:[CampusWidgetEvent], week:Date) -> [CampusWidgetEvent] {
        guard !incoming.isEmpty else { return old }
        return (old.filter { monday($0.time) != monday(week) } + incoming).sorted { $0.time < $1.time }
    }
    static func schedule(rows:[[String]],week:Date,blocks:String) -> [CampusWidgetEvent] {
        var result = [CampusWidgetEvent]()
        for (i,row) in rows.enumerated() where row.count >= 8 {
            let numbers = row[0].split(whereSeparator:{ !$0.isNumber }).compactMap { Int($0) }
            let block = numbers.count >= 2 ? ((numbers.first ?? 1)-1)/2 : i
            for day in 0..<7 {
                let name = row[day+1].trimmingCharacters(in:.whitespacesAndNewlines)
                guard !name.isEmpty, name != "-", name != "—",
                      let date = calendar.date(byAdding:.day,value:day,to:monday(week)),
                      let time = start(blocks,block,date:date) else { continue }
                result.append(CampusWidgetEvent(id:UUID(),name:name,time:time,end:time.addingTimeInterval(6000),teachingSlot:block))
            }
        }
        return result.sorted { $0.time < $1.time }
    }
}
private struct BlockSettings:View {
    @AppStorage("campus.blocks") private var blocks = StudyClock.defaults
    var body:some View {
        Form {
            ForEach(0..<6,id:\.self) { i in
                DatePicker(StudyRoomList.labels[i]+" 节",selection:Binding(get:{
                    StudyClock.start(blocks,i,date:Date()) ?? Date()
                },set:{ date in
                    var list = blocks.components(separatedBy:",")
                    guard list.indices.contains(i) else { return }
                    let c = StudyClock.calendar
                    list[i] = String(format:"%02d:%02d",c.component(.hour,from:date),c.component(.minute,from:date))
                    blocks = list.joined(separator:",")
                }),displayedComponents:.hourAndMinute)
            }
            Text("默认时间为示例。每两节按 100 分钟估算，请按本学期作息调整开始时间，保存课表后再更新提醒。").font(.footnote)
        }.environment(\.timeZone,StudyClock.calendar.timeZone).navigationTitle("节次时间")
    }
}
