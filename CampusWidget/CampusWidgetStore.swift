import Foundation
import WidgetKit

struct CampusWidgetStyle: Codable, Equatable {
    var title = "哈小工日程"
    var layout = 0
    var color = 0
    var content = 0
    var theme = 0
    var opacity = 0.2
    var days = 7
    var serif = false
    var path: String { content == 1 ? "exams" : content == 3 ? "timetable" : "agenda" }
    func upcoming(_ items:[CampusWidgetEvent], at now:Date) -> [CampusWidgetEvent] {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        let stop = calendar.date(byAdding:.day,value:max(1,days),to:calendar.startOfDay(for:now)) ?? .distantFuture
        return items.filter { ($0.end ?? $0.time) > now && (layout == 0 || $0.time < stop) }.sorted { $0.time < $1.time }
    }
}

struct CampusWidgetEvent: Codable, Identifiable {
    let id: UUID
    let name: String
    let time: Date
    var end:Date? = nil
}

enum CampusWidgetStore {
    static var group: URL? {
        guard let identifier = Bundle.main.object(forInfoDictionaryKey: "CampusAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
    private static func read<T: Decodable>(_ type: T.Type, file: String) -> T? {
        guard let url = group?.appending(path: file), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    private static func write(_ data: Data, file: String) throws {
        guard let url = group?.appending(path: file) else { throw CocoaError(.fileWriteNoPermission) }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadTimelines(ofKind: "CampusAgenda")
    }
    static func style(slot: Int) -> CampusWidgetStyle {
        read(CampusWidgetStyle.self, file: "style-\(slot).json") ?? CampusWidgetStyle()
    }
    static func save(_ style: CampusWidgetStyle, slot: Int) throws {
        try write(JSONEncoder().encode(style), file: "style-\(slot).json")
    }
    static func events(exams: Bool) -> [CampusWidgetEvent] {
        read([CampusWidgetEvent].self, file: exams ? "exams.json" : "agenda.json") ?? []
    }
    static func courses() -> [CampusWidgetEvent] {
        read([CampusWidgetEvent].self,file:"courses.json") ?? []
    }
    static func updateCourses(_ events:[CampusWidgetEvent]) {
        if let bytes = try? JSONEncoder().encode(events) { try? write(bytes,file:"courses.json") }
    }
    static func items(_ style:CampusWidgetStyle, now:Date) -> [CampusWidgetEvent] {
        let source:[CampusWidgetEvent]
        switch style.content {
        case 1: source = events(exams:true)
        case 2: source = events(exams:false)+events(exams:true)+courses()
        case 3: source = courses()
        default: source = events(exams:false)
        }
        return style.upcoming(source,at:now)
    }
    static func updateAgenda(_ data: Data) {
        try? write(data, file: "agenda.json")
    }
    static func updateExams(_ exams: [CampusWidgetEvent]) {
        if let data = try? JSONEncoder().encode(exams) { try? write(data, file: "exams.json") }
    }
}
