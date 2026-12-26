import SwiftUI
import UserNotifications
import ActivityKit
import Charts

@MainActor
final class FocusStore: ObservableObject {
    @Published private(set) var engine: FocusEngine
    @Published var message = ""
    private static let file = CampusFiles.snapshots.appending(path: "focus.json")
    private var scheduling: Task<Void,Never>?
    private var activity: Activity<FocusActivity>?
    private let noticePrefix = "campus.focus."

    init() {
        engine = (try? JSONDecoder().decode(FocusEngine.self, from: Data(contentsOf: Self.file))) ?? FocusEngine()
        activity = Activity<FocusActivity>.activities.first
        if engine.sync(Date()) || (activity != nil && engine.run == nil) {
            persist()
            refreshLive()
        }
    }
    func start(_ plan: FocusPlan) {
        guard engine.run == nil else { return }
        message = ""
        engine.plan = plan
        engine.start(at: Date())
        update()
    }
    func pauseOrResume() { engine.pauseOrResume(Date()); update() }
    func skipRest() { engine.skipRest(Date()); update() }
    func stop() {
        let count = engine.history.count
        engine.stop(Date())
        message = count < engine.history.count ? "本次专注已计入统计" : "已结束，未满一分钟的时段未计入统计"
        update()
    }
    func remove(_ id: UUID) { engine.history.removeAll { $0.id == id }; persist() }
    func tick(_ now: Date, foreground: Bool) {
        guard engine.sync(now) else { return }
        if foreground && engine.plan.alerts { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if engine.run == nil { message = "本轮自习已完成，辛苦了！" }
        persist()
        refreshLive()
    }
    private func persist() {
        do {
            try FileManager.default.createDirectory(at: CampusFiles.snapshots, withIntermediateDirectories: true)
            try JSONEncoder().encode(engine).write(to: Self.file, options: [.atomic, .completeFileProtection])
        } catch { message = "本机记录保存失败，退出前请检查存储空间。" }
    }
    private func update() {
        persist()
        refreshLive()
        let previous = scheduling
        previous?.cancel()
        scheduling = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: (0..<24).map { noticePrefix + String($0) })
            let events = engine.run?.notifications() ?? []
            guard !events.isEmpty else { return }
            do {
                guard try await center.requestAuthorization(options: [.alert,.sound]) else {
                    if !Task.isCancelled { message = "通知未开启，计时仍可继续。" }
                    return
                }
                for (index,event) in events.enumerated() {
                    guard !Task.isCancelled else { return }
                    let delay = event.0.timeIntervalSinceNow
                    if delay <= 0 { continue }
                    let content = UNMutableNotificationContent()
                    content.title = "番茄自习"
                    content.body = event.1
                    content.sound = .default
                    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1,delay), repeats: false)
                    try await center.add(UNNotificationRequest(identifier: noticePrefix + String(index), content: content, trigger: trigger))
                }
            } catch { if !Task.isCancelled { message = "部分提醒未能设置，请检查通知权限。" } }
        }
    }
    private func refreshLive() {
        guard let run = engine.run, run.plan.live else {
            if let old = activity {
                activity = nil
                Task { await old.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        let now = Date()
        let state = FocusActivity.ContentState(start: now.addingTimeInterval(-run.elapsed(now)), finish: run.finish,
                                               paused: run.since == nil)
        let content = ActivityContent(state: state, staleDate: run.finish)
        if let current = activity, current.activityState == .active || current.activityState == .stale {
            Task { await current.update(content) }
        } else {
            do { activity = try Activity.request(attributes: FocusActivity(session: UUID()), content: content) }
            catch { message = "实时活动不可用，应用内计时仍可继续。" }
        }
    }
}

struct FocusView: View {
    @EnvironmentObject private var store: FocusStore
    @State private var plan = FocusPlan()
    @State private var confirm = false
    @FocusState private var editing: Bool
    var body: some View {
        List {
            if let run = store.engine.run {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let elapsed = run.elapsed(tick.date)
                        let seconds = run.plan.stopwatch ? Int(elapsed) : max(0,Int(ceil(run.duration - elapsed)))
                        let tint: Color = run.resting ? .teal : .orange
                        VStack(spacing: 12) {
                            Text(run.plan.label).font(.headline)
                            ZStack {
                                Circle().stroke(tint.opacity(0.14), lineWidth: 11)
                                Circle().trim(from: 0, to: min(1,run.plan.stopwatch ? elapsed.truncatingRemainder(dividingBy: 60)/60 : elapsed/run.duration))
                                    .stroke(tint, style: StrokeStyle(lineWidth: 11,lineCap: .round)).rotationEffect(.degrees(-90))
                                VStack {
                                    Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                                        .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.5)
                                        .contentTransition(.numericText()).lineLimit(1)
                                    Text(run.since == nil ? "已暂停" : run.title).font(.subheadline)
                                }.padding(18)
                            }.frame(width: 206, height: 206).padding()
                            Button(run.since == nil ? "继续" : "暂停") { store.pauseOrResume() }
                                .buttonStyle(.borderedProminent).controlSize(.large).tint(tint)
                        }.frame(maxWidth: .infinity).padding(.vertical)
                    }
                    if run.resting { Button("跳过休息") { store.skipRest() } }
                    Button("结束自习",role: .destructive) { confirm = true }
                }
            } else {
                Section {
                    Picker("模式", selection: $plan.stopwatch) {
                        Text("番茄循环").tag(false)
                        Text("自由正计时").tag(true)
                    }.pickerStyle(.segmented)
                    HStack {
                        Image(systemName: "tag").foregroundStyle(.teal)
                        TextField("专注标签", text: $plan.label).focused($editing).submitLabel(.done)
                    }
                    if !plan.stopwatch {
                        Stepper("专注 \(plan.minutes) 分钟", value: $plan.minutes, in: 1...180)
                        Stepper("休息 \(plan.rest) 分钟", value: $plan.rest, in: 1...60)
                        Stepper("循环 \(plan.rounds) 轮", value: $plan.rounds, in: 1...12)
                        Toggle("阶段提醒与振动", isOn: $plan.alerts)
                    }
                    Toggle("锁屏实时活动", isOn: $plan.live)
                    Button { editing = false; store.start(plan) } label: {
                        Label(plan.stopwatch ? "开始正计时" : "开始专注", systemImage: "play.fill")
                            .frame(maxWidth: .infinity).padding(.vertical,5)
                    }.buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("focus.start")
                } footer: {
                    Text("满 1 分钟的专注计入统计，休息不计时。锁屏倒计时含轮间休息。后台提醒和实时活动受系统权限、时长与专注模式限制。")
                }
            }
            if !store.message.isEmpty { Text(store.message).font(.footnote) }
            Section {
                let total = store.engine.records(from: Date(), through: Date()).reduce(0) { $0 + $1.seconds }
                LabeledContent("今日专注", value: "\(total/60) 分钟")
                NavigationLink("专注统计") { FocusStatistics() }
            }
        }
        .onAppear { plan = store.engine.plan }
        .navigationTitle("番茄自习").scrollDismissesKeyboard(.interactively)
        .confirmationDialog("结束本次自习？", isPresented: $confirm, titleVisibility: .visible) {
            Button("结束并记录",role: .destructive) { store.stop() }
        }
    }
}

private struct FocusStatistics: View {
    @EnvironmentObject private var store: FocusStore
    @State private var range = 7
    @State private var first = Date()
    @State private var last = Date()
    @State private var removing: FocusLog?
    private var calendar: Calendar { StudyClock.calendar }
    private var records: [FocusLog] {
        let start = calendar.date(byAdding: .day, value: 1-range, to: Date()) ?? Date()
        return store.engine.records(from: range == 0 ? first : start, through: range == 0 ? last : Date())
    }
    var body: some View {
        let rows = records
        let byLabel = Dictionary(grouping: rows, by: \.label)
        List {
            Section {
                Picker("统计范围", selection: $range) {
                    Text("今天").tag(1); Text("近一周").tag(7); Text("近一月").tag(30)
                    Text("近一年").tag(365); Text("自定义").tag(0)
                }
                if range == 0 {
                    DatePicker("开始",selection: $first,in: ...last,displayedComponents: .date)
                    DatePicker("结束",selection: $last,in: first...Date(),displayedComponents: .date)
                }
                LabeledContent("累计 \(rows.count) 次", value: "\(rows.reduce(0){$0+$1.seconds}/60) 分钟")
                if !rows.isEmpty {
                    Chart(rows) { log in
                        BarMark(x: .value("日期",log.end, unit: range == 365 ? .month : range == 1 ? .hour : .day),
                                y: .value("分钟",Double(log.seconds)/60)).foregroundStyle(.teal)
                    }.frame(height: 152)
                    ForEach(byLabel.keys.sorted(),id:\.self) { label in
                        LabeledContent(label, value: "\((byLabel[label] ?? []).reduce(0){$0+$1.seconds}/60) 分钟")
                    }
                }
            }
            Section("专注记录") {
                if rows.isEmpty { Text("暂无专注记录").foregroundStyle(.secondary) }
                ForEach(rows) { entry in
                    LabeledContent {
                        Text("\(entry.seconds/60) 分钟")
                    } label: {
                        Text(entry.label)
                        Text(entry.end.formatted(date:.abbreviated,time:.shortened))
                    }.swipeActions { Button("删除",role:.destructive) { removing = entry } }
                }
            }
        }.navigationTitle("专注统计").environment(\.timeZone,calendar.timeZone)
            .alert("删除这条专注记录？",isPresented: Binding(get:{ removing != nil },set:{ if !$0 { removing = nil } }),presenting: removing) { log in
                Button("删除",role:.destructive) { store.remove(log.id) }
                Button("取消",role:.cancel) {}
            }
    }
}
