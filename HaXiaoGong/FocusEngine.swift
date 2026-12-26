import Foundation

struct FocusPlan: Codable, Equatable {
    var label = "专注自习"
    var minutes = 25
    var rest = 5
    var rounds = 4
    var stopwatch = false
    var alerts = false
    var live = false
}

struct FocusLog: Codable, Identifiable {
    var id = UUID()
    let label: String
    let end: Date
    let seconds: Int
}

struct FocusRun: Codable {
    let plan: FocusPlan
    var round = 1
    var resting = false
    var since: Date?
    var accumulated: TimeInterval = 0

    var duration: TimeInterval { Double(resting ? plan.rest : plan.minutes) * 60 }
    func elapsed(_ now: Date) -> TimeInterval {
        accumulated + (since.map { max(0,now.timeIntervalSince($0)) } ?? 0)
    }
    var deadline: Date? {
        guard !plan.stopwatch else { return nil }
        return since?.addingTimeInterval(duration - accumulated)
    }
    var finish: Date? {
        let remaining = plan.rounds - round
        let intervals = remaining * (plan.minutes + plan.rest) + (resting ? -plan.rest : 0)
        return deadline?.addingTimeInterval(Double(intervals * 60))
    }
    var title: String { plan.stopwatch ? "自由正计时" : (resting ? "休息中" : "正在专注") + " · 第 \(round)/\(plan.rounds) 轮" }
    var final: Bool { !resting && round >= plan.rounds }

    mutating func next(at date: Date) {
        if resting { round += 1 }
        resting.toggle()
        accumulated = 0
        since = date
    }

    func notifications() -> [(Date,String)] {
        guard plan.alerts, !plan.stopwatch else { return [] }
        var copy = self
        var result: [(Date,String)] = []
        while let end = copy.deadline, result.count < 23 {
            let body = copy.final ? "全部专注已完成" : copy.resting ? "休息结束，开始第 \(copy.round + 1) 轮" : "第 \(copy.round) 轮完成，休息 \(plan.rest) 分钟"
            result.append((end,body))
            if copy.final { break }
            copy.next(at: end)
        }
        return result
    }
}

// Every transition is calculated from its original deadline, including after suspension.
struct FocusEngine: Codable {
    var plan = FocusPlan()
    var run: FocusRun?
    var history: [FocusLog] = []

    mutating func start(at now: Date) {
        guard run == nil else { return }
        plan.minutes = min(180, max(1,plan.minutes))
        plan.rest = min(60, max(1,plan.rest))
        plan.rounds = min(12, max(1,plan.rounds))
        plan.label = String(plan.label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        if plan.label.isEmpty { plan.label = "专注自习" }
        run = FocusRun(plan: plan, since: now)
    }
    private mutating func record(_ current: FocusRun, at date: Date) {
        let seconds = Int(current.deadline == date ? current.duration : current.elapsed(date))
        guard !current.resting, seconds >= 60 else { return }
        history.insert(FocusLog(label: current.plan.label, end: date, seconds: seconds), at: 0)
    }
    @discardableResult mutating func sync(_ now: Date) -> Bool {
        var changed = false
        while var current = run, let end = current.deadline, end <= now {
            changed = true
            record(current, at: end)
            if current.final { run = nil; break }
            current.next(at: end)
            run = current
        }
        return changed
    }
    mutating func pauseOrResume(_ now: Date) {
        sync(now)
        guard var current = run else { return }
        if current.since == nil { current.since = now }
        else { current.accumulated = current.elapsed(now); current.since = nil }
        run = current
    }
    mutating func skipRest(_ now: Date) {
        sync(now)
        guard var current = run, current.resting else { return }
        current.next(at: now)
        run = current
    }
    mutating func stop(_ now: Date) {
        sync(now)
        if let current = run { record(current,at: now) }
        run = nil
    }
    func records(from start: Date, through end: Date) -> [FocusLog] {
        let cal = StudyClock.calendar
        let from = cal.startOfDay(for: start)
        let stop = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: end)) ?? end
        return history.filter { $0.end >= from && $0.end < stop }
    }
}
