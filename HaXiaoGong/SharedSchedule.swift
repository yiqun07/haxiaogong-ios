import Foundation
import zlib

// Android HXG1 uses a 20-week, Monday-first occupancy map. HXG2 adds lesson details.
struct SharedSchedule: Codable, Equatable {
    struct Lesson: Codable, Equatable {
        var name: String
        var room: String
        var day: Int       // 1 ... 7
        var start: Int     // 0 ... 5
        var end: Int
        var weeks: Int
        var description: String { [name, room].filter { !$0.isEmpty }.joined(separator: " · ") }
    }
    var nickname: String
    var term: String
    var bits: [UInt8] = []
    var lessons: [Lesson] = []
    var covered: Int? = nil // Optional coverage for single-week imports. Other clients can ignore it.

    static func bit(_ week: Int, _ day: Int, _ slot: Int) -> Int {
        (week - 1) * 42 + (day - 1) * 6 + slot
    }
    func status(week: Int, day: Int, slot: Int) -> Bool? {
        guard (1...20).contains(week), (1...7).contains(day), (0..<6).contains(slot),
              (covered ?? 0xfffff) & (1 << (week - 1)) != 0 else { return nil }
        let position = Self.bit(week, day, slot)
        return bits.count == 105 ? (bits[position / 8] & (1 << (position % 8))) != 0 :
            lessons.contains { $0.day == day && $0.start <= slot && $0.end >= slot && $0.weeks & (1 << (week - 1)) != 0 }
    }
    func detail(_ week: Int, _ day: Int, _ slot: Int) -> String {
        guard let busy = status(week: week, day: day, slot: slot) else { return "缺少该周课表" }
        guard busy else { return "空闲" }
        let titles = lessons.filter { $0.day == day && $0.start <= slot && $0.end >= slot && $0.weeks & (1 << (week - 1)) != 0 }
            .map(\.description).filter { !$0.isEmpty }
        return titles.isEmpty ? "有课" : titles.joined(separator: "\n")
    }
    static func local(courses: [CampusWidgetEvent], semester: Date, blocks: String) -> SharedSchedule? {
        let calendar = StudyClock.calendar
        let first = StudyClock.monday(semester)
        let date = calendar.dateComponents([.year, .month, .day], from: first)
        let term = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        var table = SharedSchedule(nickname: "我", term: term, covered: 0)
        for event in courses {
            let week = weekNumber(semester: semester, on: event.time)
            guard (1...20).contains(week) else { continue }
            guard let block = event.teachingSlot ?? StudyClock.slot(blocks, now: event.time), (0..<6).contains(block) else { return nil }
            let mask = 1 << (week - 1)
            table.covered = (table.covered ?? 0) | mask
            table.lessons.append(Lesson(name: String(event.name.prefix(200)), room: "", day: StudyClock.weekday(event.time) + 1,
                                        start: block, end: block, weeks: mask))
        }
        return table.lessons.isEmpty ? nil : table
    }
    static func weekNumber(semester: Date, on date: Date) -> Int {
        (StudyClock.calendar.dateComponents([.day], from: StudyClock.monday(semester), to: StudyClock.monday(date)).day ?? 0) / 7 + 1
    }
    var weekList: [Int] { (1...20).filter { (covered ?? 0xfffff) & (1 << ($0 - 1)) != 0 } }

    private static var invalid: CampusError { .message("课表口令不完整或格式有误，请重新复制。") }
    private static func base64(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private static func bytes(_ text: String) throws -> Data {
        let s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard s.utf8.count <= 8192, let data = Data(base64Encoded: s + String(repeating: "=", count: (4 - s.utf8.count % 4) % 4)) else { throw invalid }
        return data
    }
    private static func transform(_ data: Data, compress: Bool) throws -> Data {
        guard !data.isEmpty, data.count <= 262144 else { throw invalid }
        var stream = z_stream()
        let result = compress ? deflateInit2_(&stream, 9, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
                              : inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard result == Z_OK else { throw invalid }
        defer { if compress { deflateEnd(&stream) } else { inflateEnd(&stream) } }
        var out = [UInt8](repeating: 0, count: compress ? 6145 : 262145)
        let status = data.withUnsafeBytes { input in
            out.withUnsafeMutableBytes { buffer -> Int32 in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = buffer.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(buffer.count)
                return compress ? deflate(&stream, Z_FINISH) : inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.avail_in == 0, stream.avail_out > 0 else {
            if compress { throw CampusError.message("课表过大，请选择仅分享空课。") }
            throw invalid
        }
        return Data(out.prefix(Int(stream.total_out)))
    }

    func code(full: Bool, name: String) throws -> String {
        let alias = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16))
        var payload: [String: Any] = ["n": alias.isEmpty ? "同学" : alias, "t": term]
        if let covered { payload["w"] = covered }
        if full {
            guard !lessons.isEmpty else { throw Self.invalid }
            payload["c"] = lessons.map { [$0.name, $0.room, $0.day, $0.start, $0.end, $0.weeks] as [Any] }
        } else {
            var map = [UInt8](repeating: 0, count: 105)
            for week in weekList {
                for day in 1...7 {
                    for slot in 0..<6 where status(week: week, day: day, slot: slot) == true {
                        let i = Self.bit(week, day, slot)
                        map[i / 8] |= 1 << (i % 8)
                    }
                }
            }
            payload["b"] = Self.base64(Data(map))
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return (full ? "HXG2:" : "HXG1:") + Self.base64(try Self.transform(data, compress: true))
    }

    static func parse(_ text: String) throws -> Self {
        guard text.utf8.count <= 65536, let match = text.range(of: #"HXG[12]:[A-Za-z0-9_-]+=*"#, options: .regularExpression) else {
            throw CampusError.message("请粘贴包含 HXG1: 或 HXG2: 的课表口令。")
        }
        let token = text[match]
        let json = try transform(bytes(String(token.dropFirst(5))), compress: false)
        guard let obj = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { throw invalid }
        let nick = (obj["n"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var table = Self(nickname: nick.isEmpty ? "好友" : String(nick.prefix(24)), term: String((obj["t"] as? String ?? "").prefix(60)))
        if let mask = obj["w"] {
            guard let weeks = mask as? Int, (1...0xfffff).contains(weeks) else { throw invalid }
            table.covered = weeks
        }
        if token.hasPrefix("HXG1:") {
            let data = try bytes(obj["b"] as? String ?? "")
            guard data.count == 105 else { throw invalid }
            table.bits = Array(data)
        } else {
            guard let rows = obj["c"] as? [[Any]], !rows.isEmpty, rows.count <= 1024 else { throw invalid }
            for row in rows {
                guard row.count == 6, let name = row[0] as? String, let room = row[1] as? String,
                      let day = row[2] as? Int, let s = row[3] as? Int, let e = row[4] as? Int, let mask = row[5] as? Int,
                      name.count <= 512, room.count <= 512, (1...7).contains(day), (0..<6).contains(s),
                      (s..<6).contains(e), (1...0xfffff).contains(mask) else { throw invalid }
                table.lessons.append(.init(name: name, room: room, day: day, start: s, end: e, weeks: mask))
            }
        }
        return table
    }
}
