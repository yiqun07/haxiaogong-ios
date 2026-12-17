import Foundation
import CryptoKit
import SwiftUI
import WebKit

enum WalletKind: String, CaseIterable, Identifiable, Codable {
    case card, net, power, hot, water
    var id: String { rawValue }
    var title: String {
        switch self {
        case .card: "一卡通"
        case .net: "校园网"
        case .power: "空调电费"
        case .hot: "宿舍热水"
        case .water: "社慧通饮水卡"
        }
    }
    var icon: String {
        switch self {
        case .card: "creditcard.fill"
        case .net: "wifi"
        case .power: "bolt.fill"
        case .hot: "shower.fill"
        case .water: "drop.fill"
        }
    }
}
enum Cash {
    static func cents(_ value: String) -> Int? {
        let cleaned = value.trimmingCharacters(in: CharacterSet(charactersIn:"¥￥元 \n\t"))
        guard cleaned.range(of: #"^-?[0-9]{1,8}(?:\.[0-9]{1,6})?$"#, options:.regularExpression) != nil,
              let amount = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var scaled = amount * 100, rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }
    static func label(_ value: Int) -> String { String(format: "¥%.2f", Double(value)/100) }
    static func room(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if value.isEmpty { return "" }
        return value.range(of: #"^\d{1,2}[A-Z]?#\d{2,5}[A-Z]?$"#, options:.regularExpression) == nil ? nil : value
    }
}
struct WalletPoint: Codable, Identifiable {
    var id = UUID()
    let time: Date
    let cents: Int
}
struct CampusBill: Codable, Identifiable {
    var id = UUID()
    let title: String
    let period: String
    let amount: Int
}
enum PaymentPortal {
    static func permits(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.host == "hebgydxwh.mp.sinojy.cn",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return false }
        return true
    }

    static func error(_ state: String) -> CampusError {
        switch state {
        case "origin", "login": return .message("请先在缴费平台完成登录，再点同步。")
        case "waiting": return .message("网页还没提供账号。请点官网右下角「我的」，确认已登录后再同步。")
        case "incomplete": return .message("官网已返回用户信息，但缺少有效账号或学号。请打开「我的」后重试。")
        case "client": return .message("已识别账号，缴费服务还未就绪。请打开「账单缴费」后再点同步。")
        case "refused": return .message("平台拒绝了本次查询。请点右上角刷新，重新认证后再同步。")
        case "changed": return .message("同步时账号或页面发生变化，本次结果未保存。请确认当前账号后重试。")
        case "network": return .message("已识别账号，但查询连接失败。请检查网络后重试。")
        case "timeout": return .message("已识别账号，但查询超时。请稍后再试。")
        case "unavailable": return .message("已识别账号，平台未返回可读取的余额或账单。请稍后重试。")
        default: return .message("未能读取缴费网页。请刷新页面后再同步。")
        }
    }
}

struct WalletData: Codable {
    var owner = ""
    var room = ""
    var electricity = true
    var hotWater = false
    var current: [WalletKind:WalletPoint] = [:]
    var history: [WalletKind:[WalletPoint]] = [:]
    var bills: [String:[CampusBill]] = [:]
    var charges: [WaterCharge] = []
    var netPackage = ""
    var waterAccount = ""
    mutating func record(_ kind: WalletKind, _ cents: Int, at time: Date = Date()) {
        let point = WalletPoint(time: time, cents: cents)
        current[kind] = point
        var series = history[kind] ?? []
        if let last = series.last, last.cents == cents, time.timeIntervalSince(last.time) < 600 {
            series.removeLast()
        }
        series.append(point)
        history[kind] = Array(series.suffix(1200))
    }
    mutating func forget(_ kind: WalletKind) {
        current[kind] = nil
        history[kind] = nil
    }
    mutating func changeRoom(_ value: String, power: Bool, hot: Bool) {
        if value != room || !power { forget(.power) }
        if value != room || !hot { forget(.hot) }
        room = value
        electricity = power
        hotWater = hot
    }
    mutating func clearSchool() {
        for kind in WalletKind.allCases where kind != .water { forget(kind) }
        owner = ""; room = ""; bills = [:]; netPackage = ""; hotWater = false
    }
    mutating func clearWater() {
        forget(.water); charges = []; waterAccount = ""
    }
    static func ownerKey(_ student: String) -> String {
        Data(SHA256.hash(data: Data(student.utf8))).base64EncodedString()
    }
    func roomForQuery(student: String) -> String {
        owner.isEmpty || owner == Self.ownerKey(student) ? room : ""
    }
    mutating func accept(_ payload: CampusJSON, net: CampusJSON?) throws -> [String] {
        let student = payload.text("student")
        guard student.range(of: "^[0-9a-zA-Z]{5,24}$", options:.regularExpression) != nil else {
            throw CampusError.message("登录已失效，请在缴费平台重新登录。")
        }
        let identity = Self.ownerKey(student)
        let changed = !owner.isEmpty && owner != identity
        if changed { clearSchool() }
        owner = identity
        var missing: [String] = changed ? ["已切换学校账号，请重新设置宿舍"] : []
        let amounts = payload.object("balances")
        var requested: [WalletKind] = [.card, .net]
        if !room.isEmpty && electricity { requested.append(.power) }
        if !room.isEmpty && hotWater { requested.append(.hot) }
        for kind in requested {
            let value = kind == .net ? net?.text("accountFee") ?? "" : amounts.text(kind.rawValue)
            if let cents = Cash.cents(value) {
                record(kind,cents)
                if kind == .net { netPackage = net?.text("packageName") ?? "" }
            } else { missing.append(kind.title) }
        }
        let records = payload.object("bills")
        for key in ["1","2","3"] {
            guard let rows = records[key] as? [CampusJSON] else { missing.append("账单"); continue }
            let parsed: [CampusBill] = rows.compactMap { row in
                guard let cents = Cash.cents(row.text("amount")) else { return nil }
                return CampusBill(title:row.text("title"),period:row.text("period"),amount:cents)
            }
            if parsed.count == rows.count { bills[key] = parsed } else { missing.append("账单") }
        }
        return Array(Set(missing)).sorted()
    }
}

@MainActor
final class CampusWallet: ObservableObject {
    @Published private(set) var snapshot = WalletData()
    @Published var status = ""
    @Published var busy = false
    @Published var waterSignedIn = false
    @Published var smsAllowed = Date.distantPast
    let water = WaterClient()
    private static var file: URL { URL.applicationSupportDirectory.appending(path:"CampusWallet.json") }
    init() {
        if let bytes = try? Data(contentsOf: Self.file), let cache = try? JSONDecoder().decode(WalletData.self, from:bytes) {
            snapshot = cache
        }
        waterSignedIn = water.hasLogin
    }
    func save(_ data: WalletData) {
        snapshot = data
        do {
            var file = Self.file
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(data).write(to:file,options:[.atomic,.completeFileProtection])
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try file.setResourceValues(options)
        } catch { status = "本机保存失败，请检查存储空间。" }
    }
    func readPlatform(_ web: WKWebView) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        status = "正在等待官网确认账号…"
        do {
            guard let url = Bundle.main.url(forResource:"balances",withExtension:"js",subdirectory:"Web/Campus") else {
                throw PaymentPortal.error("script")
            }
            let text = try String(contentsOf:url, encoding:.utf8)
            func call(_ action: String, expecting state: String, options: CampusJSON = [:]) async throws -> CampusJSON {
                try Task.checkCancellation()
                guard PaymentPortal.permits(web.url), !web.isLoading else {
                    throw PaymentPortal.error(action == "prepare" ? "origin" : "changed")
                }
                var input = options
                input["action"] = action
                // Only this portal needs its SPA's page-world request client.
                let result = try await web.callAsyncJavaScript(text, arguments:["options":input], in:nil, contentWorld:.page)
                try Task.checkCancellation()
                guard PaymentPortal.permits(web.url), !web.isLoading else { throw PaymentPortal.error("changed") }
                guard let value = result as? String,
                      let payload = try JSONSerialization.jsonObject(with:Data(value.utf8)) as? CampusJSON else {
                    throw PaymentPortal.error("invalid")
                }
                guard payload.text("state") == state else { throw PaymentPortal.error(payload.text("state")) }
                return payload
            }
            let account = try await call("prepare", expecting:"ready")
            let student = account.text("student")
            guard student.range(of:"^[a-zA-Z0-9]{5,24}$",options:.regularExpression) != nil,
                  account.text("id").range(of:"^[1-9][0-9]{0,19}$",options:.regularExpression) != nil else {
                throw PaymentPortal.error("incomplete")
            }
            status = "已识别账号，正在查询余额与账单…"
            let identity: CampusJSON = ["student":student, "id":account.text("id")]
            var input = identity
            input["room"] = snapshot.roomForQuery(student:student)
            input["electricity"] = snapshot.electricity
            input["hotWater"] = snapshot.hotWater
            let payload = try await call("sync", expecting:"ok", options:input)
            guard payload.text("student") == student else { throw PaymentPortal.error("changed") }
            status = "正在查询校园网费…"
            let net = try? await Self.networkFee(student:student)
            _ = try await call("verify", expecting:"verified", options:identity)
            var next = snapshot
            let missing = try next.accept(payload, net:net)
            status = missing.isEmpty ? "校园余额与账单已同步" : "未更新或需确认：" + missing.joined(separator:"、") + "。请以官网为准。"
            save(next)
        } catch let error as CampusError { status = error.localizedDescription }
        catch is CancellationError { status = "已取消同步" }
        catch { status = PaymentPortal.error("script").localizedDescription }
    }
    private static func networkFee(student:String) async throws -> CampusJSON? {
        var url = URLComponents(string:"https://web6.hitwh.edu.cn/api/pay/account-info")!
        url.queryItems = [URLQueryItem(name:"user_id",value:student)]
        let session = URLSession(configuration:.ephemeral,delegate:SameOriginRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (data,response) = try await session.data(for: URLRequest(url:url.url!, timeoutInterval:8))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try JSONSerialization.jsonObject(with:data) as? CampusJSON
    }
}
