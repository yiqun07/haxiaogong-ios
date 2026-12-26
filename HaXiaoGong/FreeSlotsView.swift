import SwiftUI

private struct Classmate: Identifiable, Codable {
    var id = UUID()
    var note: String
    var color: Int
    var table: SharedSchedule
    var name: String { note.isEmpty ? table.nickname : note }
    static let colors: [Color] = [.teal,.indigo,.orange,.pink,.blue,.purple]
    var tint: Color { Self.colors.indices.contains(color) ? Self.colors[color] : .teal }
}

struct RoomSelection: Identifiable {
    var week: Int
    var day: Int
    var slot: Int
    var id: Int { SharedSchedule.bit(week, day, slot) }
}

struct FreeSlotsView: View {
    @AppStorage("campus.semester") private var semester = 0.0
    @AppStorage("campus.blocks") private var blocks = StudyClock.defaults
    @State private var own: SharedSchedule?
    @State private var friends: [Classmate] = []
    @State private var omitted = Set<UUID>()
    @State private var includeSelf = true
    @State private var week = 1
    @State private var selected: RoomSelection?
    @State private var editor: Classmate?
    @State private var adding = false
    @State private var sharing = false
    @State private var error = ""
    private static let file = CampusFiles.snapshots.appending(path: "classmates.json")
    private static let days = ["一","二","三","四","五","六","日"]
    private var members: [(String, SharedSchedule)] {
        var list: [(String, SharedSchedule)] = []
        if includeSelf, let own { list.append(("我", own)) }
        for friend in friends where !omitted.contains(friend.id) { list.append((friend.name,friend.table)) }
        return list
    }

    var body: some View {
        List {
            Section {
                if semester <= 0 {
                    NavigationLink("先设置学期首日") { CampusCalendar(url: nil) }
                } else if own == nil {
                    NavigationLink("从课表同步本学期课程") { CampusAcademicView(item: .timetable) }
                }
                HStack {
                    Button("分享我的课表",systemImage:"square.and.arrow.up") { sharing = true }.disabled(own == nil)
                    Spacer()
                    Button("添加好友口令",systemImage:"person.badge.plus") { adding = true }
                        .accessibilityIdentifier("slots.add")
                }.buttonStyle(.borderless).font(.subheadline)
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            } footer: {
                if own == nil && !friends.isEmpty {
                    Text("尚无本人的本学期课表，当前仅比较已选好友。")
                } else {
                    Text("仅在本机比对。请确认各自的第一教学周一致。只统计已保存的课表，不含个人日程。")
                }
            }
            if own != nil || !friends.isEmpty {
                Section("参与对比") {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            if own != nil { chip("我", tint:.teal, selected:includeSelf) { includeSelf.toggle() } }
                            ForEach(friends) { friend in
                                chip(friend.name,tint:friend.tint,selected:!omitted.contains(friend.id)) {
                                    if !omitted.insert(friend.id).inserted { omitted.remove(friend.id) }
                                }
                            }
                        }
                    }
                    ForEach(friends) { friend in
                        Button { editor = friend } label: {
                            HStack {
                                Circle().fill(friend.tint).frame(width:8,height:8)
                                Text(friend.name)
                                Spacer()
                                Text(friend.table.term).lineLimit(1).font(.caption).foregroundStyle(.secondary)
                                Image(systemName:"ellipsis.circle")
                            }
                        }
                    }
                }
                Section {
                    Stepper("第 \(week) 教学周",value:$week,in:1...20)
                    if members.isEmpty {
                        Text("请选择参与对比的人。")
                    } else {
                        let unavailable = members.filter { !$0.1.weekList.contains(week) }.map { $0.0 }
                        if !unavailable.isEmpty {
                            Text(unavailable.joined(separator:"、") + " 缺少本周课表，无法确认共同空档。").font(.footnote).foregroundStyle(.orange)
                        }
                        timetable
                    }
                } footer: {
                    Text("绿色表示所选成员都空闲，数字是有课人数，问号表示缺少课表。点格子查看详情或查找教室。")
                }
            } else {
                ContentUnavailableView("还没有课表",systemImage:"calendar.badge.plus",description:Text("可先添加好友口令，或在校历设置开学日后保存自己的课表。"))
            }
        }.navigationTitle("共同空课")
            .onAppear { load() }
            .onChange(of:semester) { _,_ in load() }
            .sheet(isPresented:$sharing) { if let own { ShareTable(table:own) } }
            .sheet(isPresented:$adding) { FriendEditor(original:nil,save:save,delete:nil) }
            .sheet(item:$editor) { item in
                FriendEditor(original:item, save:save, delete: { try write(friends.filter { $0.id != item.id }) })
            }
            .sheet(item:$selected) { pick in
                NavigationStack {
                    List {
                        Section("第 \(week) 周 · 星期\(Self.days[pick.day-1]) · \(StudyRoomList.labels[pick.slot]) 节") {
                            ForEach(Array(members.enumerated()),id:\.offset) { _,member in
                                LabeledContent(member.0,value:member.1.detail(week,pick.day,pick.slot))
                            }
                        }
                        if allFree(pick.day,pick.slot) {
                            NavigationLink("查找该时段空教室") { CampusAcademicView(item:.rooms, selection:pick) }
                        }
                    }.navigationTitle("节次详情").navigationBarTitleDisplayMode(.inline)
                        .toolbar { Button("完成") { selected = nil } }
                }.presentationDetents([.medium,.large])
            }
    }
    private func allFree(_ day: Int, _ slot: Int) -> Bool {
        !members.isEmpty && members.allSatisfy { $0.1.status(week:week,day:day,slot:slot) == false }
    }
    private var timetable: some View {
        VStack(spacing:5) {
            HStack(spacing:4) {
                Text("节次").frame(width:37)
                ForEach(Self.days,id:\.self) { Text($0).frame(maxWidth:.infinity) }
            }
            ForEach(0..<6,id:\.self) { slot in
                HStack(spacing:4) {
                    Text(StudyRoomList.labels[slot]).frame(width:37)
                    ForEach(1...7,id:\.self) { day in cell(day,slot) }
                }
            }
        }.font(.caption2).minimumScaleFactor(0.6).padding(.vertical,6)
    }
    private func cell(_ day: Int, _ slot: Int) -> some View {
        let states = members.map { $0.1.status(week:week,day:day,slot:slot) }
        let busy = states.filter { $0 == true }.count
        let free = busy == 0 && !states.contains(nil)
        let text = free ? "空" : busy > 0 ? "\(busy)" : "?"
        return Button { selected = RoomSelection(week:week,day:day,slot:slot) } label: {
            Text(text).fontWeight(.semibold).frame(maxWidth:.infinity,minHeight:36)
                .foregroundStyle(free ? Color.teal : Color.secondary)
                .background((free ? Color.teal : .gray).opacity(free ? 0.19 : 0.10),in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain)
            .accessibilityLabel("星期\(Self.days[day-1])，\(StudyRoomList.labels[slot]) 节，" + (free ? "全员空闲" : busy > 0 ? "\(busy) 人有课" : "未知"))
    }
    private func chip(_ title:String, tint:Color, selected:Bool, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Label(title,systemImage:selected ? "checkmark.circle.fill" : "circle")
                .font(.subheadline.bold()).padding(9).foregroundStyle(selected ? tint : .secondary)
                .background(tint.opacity(selected ? 0.14 : 0.04),in:Capsule())
        }.buttonStyle(.plain)
    }
    private func load() {
        let start = Date(timeIntervalSince1970:semester)
        own = semester > 0 ? SharedSchedule.local(courses:StudyClock.courses,semester:start,blocks:blocks) : nil
        let current = SharedSchedule.weekNumber(semester:start,on:Date())
        week = (1...20).contains(current) ? current : own?.weekList.first ?? 1
        if FileManager.default.fileExists(atPath:Self.file.path) {
            do { friends = try JSONDecoder().decode([Classmate].self,from:Data(contentsOf:Self.file)) }
            catch { self.error = "好友课表读取失败，已保留原文件。" }
        }
    }
    private func save(_ friend:Classmate) throws {
        var list = friends
        if let i = list.firstIndex(where:{ $0.id == friend.id }) { list[i] = friend }
        else { list.append(friend) }
        try write(list)
    }
    private func write(_ list:[Classmate]) throws {
        guard error.isEmpty else { throw CampusError.message(error) }
        try FileManager.default.createDirectory(at:CampusFiles.snapshots,withIntermediateDirectories:true)
        try JSONEncoder().encode(list).write(to:Self.file,options:[.atomic,.completeFileProtection])
        friends = list
    }
}

private struct ShareTable: View {
    let table: SharedSchedule
    @Environment(\.dismiss) private var dismiss
    @AppStorage("campus.shareNickname") private var nickname = "同学"
    @State private var full = false
    @State private var code = ""
    @State private var message = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("分享昵称",text:$nickname)
                    Toggle("包含课程名和教室",isOn:$full)
                    Text("已导入第 " + table.weekList.map(String.init).joined(separator:"、") + " 周")
                    if full {
                        Text("完整口令会包含保存的原始课程文本。请检查下方内容，确认不含隐私后再分享。").foregroundStyle(.orange)
                        ForEach(Array(Set(table.lessons.map(\.description))).sorted(),id:\.self) { Text($0).font(.footnote) }
                    }
                } footer: { Text("默认只分享忙闲、昵称、学期和覆盖周次。请提醒好友仅比较已导入的周。口令可被读取，请只分享给信任的人。") }
                Button("生成口令") {
                    do {
                        code = try table.code(full:full,name:nickname)
                        message = ""
                    } catch { message = error.localizedDescription }
                }
                if !code.isEmpty {
                    Text(code).lineLimit(4).font(.caption.monospaced())
                    Button("复制口令") {
                        let info = "哈小工课表口令 · " + (full ? "完整课表" : "仅空课") + " · 仅第 " + table.weekList.map(String.init).joined(separator:"、") + " 周\n"
                        UIPasteboard.general.setItems([["public.utf8-plain-text": info + code]], options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(600)])
                        message = "已复制，10 分钟内可粘贴。"
                    }
                }
                if !message.isEmpty { Text(message) }
            }.navigationTitle("分享我的课表").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
                .onChange(of:full) { _,_ in code = ""; message = "" }
                .onChange(of:nickname) { _,_ in code = ""; message = "" }
        }
    }
}

private struct FriendEditor: View {
    let original: Classmate?
    let save: (Classmate) throws -> Void
    let delete: (() throws -> Void)?
    @State private var note = ""
    @State private var code = ""
    @State private var color = 1
    @State private var error = ""
    @State private var confirm = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                TextField("好友备注名",text:$note)
                Picker("颜色",selection:$color) {
                    ForEach(0..<6,id:\.self) { i in Text(["青色","靛蓝","橙色","粉色","蓝色","紫色"][i]).tag(i) }
                }
                Section(original == nil ? "粘贴 HXG1 或 HXG2 口令" : "更新口令，留空则保留原课表") {
                    TextEditor(text:$code).font(.callout.monospaced()).frame(minHeight:110)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("slots.code")
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                }
                if delete != nil { Button("删除好友",role:.destructive) { confirm = true } }
            }.navigationTitle(original == nil ? "添加好友课表" : "管理好友").navigationBarTitleDisplayMode(.inline)
                .onAppear { if let original { note = original.note; color = original.color } }
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") {
                            do {
                                let table: SharedSchedule
                                if code.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, let original { table = original.table }
                                else { table = try SharedSchedule.parse(code) }
                                let alias = String(note.trimmingCharacters(in:.whitespacesAndNewlines).prefix(24))
                                try save(Classmate(id:original?.id ?? UUID(), note:alias, color:color, table:table))
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }.confirmationDialog("删除好友及本机课表？",isPresented:$confirm,titleVisibility:.visible) {
                    Button("确认删除",role:.destructive) {
                        do { try delete?(); dismiss() } catch { self.error = error.localizedDescription }
                    }
                }
        }
    }
}
