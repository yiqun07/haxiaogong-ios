import Foundation
import Security

struct WaterCharge: Codable, Identifiable {
    var id = UUID()
    let time: Date
    let cents: Int
    let after: Int?
    let title: String

    static func read(_ row: CampusJSON) -> WaterCharge? {
        let stamp = row.text("CreateDate")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var time = iso.date(from:stamp) ?? ISO8601DateFormatter().date(from:stamp)
        if time == nil, stamp.range(of: #"^\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(?:\.\d+)?$"#, options:.regularExpression) != nil {
            time = ISO8601DateFormatter().date(from:stamp.prefix(19).replacingOccurrences(of:" ",with:"T") + "+08:00")
        }
        guard let time, var amount = Cash.cents(row.text("TradeAmount")) else { return nil }
        let labels = ["TradeType","Scene","Pos"].map { row.object($0).text("Name") }.filter { !$0.isEmpty }
        let title = labels.joined(separator:" · ")
        if title.contains("充值") || title.contains("退款") { amount = abs(amount) }
        else if title.contains("消费") || title.contains("扣费") { amount = -abs(amount) }
        return WaterCharge(time:time,cents:amount,after:Cash.cents(row.text("TradeBalance")),title:title.isEmpty ? "饮水卡" : title)
    }
    static func history(_ charges:[WaterCharge], current:WalletPoint) -> [WalletPoint] {
        var balance = current.cents
        var values = [current]
        for charge in charges.sorted(by: { $0.time > $1.time }) where charge.time <= current.time {
            balance = charge.after ?? balance
            values.append(WalletPoint(time:charge.time,cents:balance))
            balance -= charge.cents
        }
        if let start = values.last, values.count > 1 {
            values.append(WalletPoint(time:start.time.addingTimeInterval(-1),cents:balance))
        }
        return values.reversed()
    }
    static func expenses(_ rows:[WaterCharge]) -> [(month:Date, cents:Int)] {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        var byMonth = [Date:Int]()
        for row in rows where row.cents < 0 {
            if let start = calendar.dateInterval(of:.month,for:row.time)?.start { byMonth[start,default:0] -= row.cents }
        }
        return byMonth.keys.sorted().map { ($0,byMonth[$0] ?? 0) }
    }
}

@MainActor
final class WaterClient {
    struct Session: Codable {
        let value:String
        let expires:Date
        let account:String
        let site:Int?
    }
    private let key:[String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"dev.hitwh.haxiaogong.water",
        kSecAttrAccount as String:"session"
    ]
    private let network:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 18
        return URLSession(configuration:config,delegate:SameOriginRedirect(),delegateQueue:nil)
    }()
    private func session() -> Session? {
        var q = key
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value) == errSecSuccess,
              let bytes = value as? Data, let saved = try? JSONDecoder().decode(Session.self,from:bytes),
              saved.expires > Date() else { return nil }
        return saved
    }
    var hasLogin:Bool { session() != nil }
    func logout() throws {
        let result = SecItemDelete(key as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else {
            throw CampusError.message("无法清除钥匙串记录，请解锁后重试。")
        }
    }
    private func save(_ saved:Session) throws {
        let fields:[String:Any] = [
            kSecValueData as String:try JSONEncoder().encode(saved),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var code = SecItemUpdate(key as CFDictionary,fields as CFDictionary)
        if code == errSecItemNotFound { code = SecItemAdd(key.merging(fields){_,v in v} as CFDictionary,nil) }
        guard code == errSecSuccess else { throw CampusError.message("钥匙串不可用，未保存水卡登录。") }
    }
    private func request(_ path:String, body:CampusJSON? = nil, login:Session? = nil) async throws -> (CampusJSON,HTTPURLResponse) {
        let url = URL(string:"https://88wise.com/api/userApp"+path)!
        var request = URLRequest(url:url)
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        if let login {
            guard login.expires > Date() else { throw CampusError.message("请重新登录社慧通。") }
            request.setValue("User="+login.value,forHTTPHeaderField:"Cookie")
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json; charset=utf-8",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        let (bytes,response) = try await network.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw CampusError.message("水卡服务暂不可用。") }
        let json = (try? JSONSerialization.jsonObject(with:bytes)) as? CampusJSON ?? [:]
        if http.statusCode == 401 || json.text("code") == "401" ||
            String(decoding:bytes.prefix(32),as:UTF8.self).lowercased().contains("please login") {
            if login != nil { try logout() }
            throw CampusError.message("请重新登录社慧通。")
        }
        guard http.statusCode == 200, json.text("code") == "0" else {
            throw CampusError.message("社慧通未完成请求。请检查登录信息或稍后重试。")
        }
        return (json,http)
    }
    static func validPhone(_ phone:String) -> Bool {
        phone.range(of:"^1[3-9][0-9]{9}$",options:.regularExpression) != nil
    }
    func send(_ phone:String) async throws {
        guard Self.validPhone(phone) else { throw CampusError.message("请输入已注册的手机号。") }
        _ = try await request("/register/app/smscode?phone="+phone)
    }
    func login(_ phone:String,code:String) async throws {
        guard Self.validPhone(phone), code.range(of:"^[0-9]{4,8}$",options:.regularExpression) != nil else {
            throw CampusError.message("请输入正确的手机号与验证码。")
        }
        let (result,http) = try await request("/register/app/useSMSCode",body:["Phone":phone,"Code":code])
        guard let fields = http.allHeaderFields as? [String:String], let url = http.url,
              let auth = HTTPCookie.cookies(withResponseHeaderFields:fields,for:url).first(where:{ $0.name == "User" }),
              !auth.value.isEmpty else { throw CampusError.message("未收到有效的登录信息，请重新登录。") }
        let user = result.object("data").object("User")
        let maxDate = Date().addingTimeInterval(90*86400)
        let saved = Session(value:auth.value,expires:min(maxDate,auth.expiresDate ?? maxDate),
                            account:String(phone.prefix(3))+"****"+String(phone.suffix(4)),site:Int(user.text("OriginSiteID")))
        try save(saved)
    }
    func read() async throws -> (Session,Int,[WaterCharge]?) {
        guard let login = session() else { throw CampusError.message("请先登录社慧通。") }
        let purse = try await request("/purse/selected",login:login).0.object("data")
        guard let cents = Cash.cents(purse.text("Balance")) else {
            throw CampusError.message("未找到已选水卡，请先在社慧通确认绑定的饮水卡。")
        }
        var moves:[WaterCharge] = []
        do {
            for page in 1...10 {
                try Task.checkCancellation()
                let json = try await request("/purse/selected/purseMove/list?page=\(page)&limit=50",login:login).0
                guard let rows = json["data"] as? [CampusJSON] else { return (login,cents,nil) }
                let parsed = rows.compactMap(WaterCharge.read)
                guard rows.count == parsed.count else { return (login,cents,nil) }
                moves += parsed
                if rows.count < 50 || moves.count >= (Int(json.text("count")) ?? 50) { break }
            }
        } catch {
            guard hasLogin else { throw error }
            return (login,cents,nil)
        }
        return (login,cents,moves.sorted { $0.time > $1.time })
    }
}

extension CampusWallet {
    func syncWater(phone:String? = nil, code:String = "") async {
        guard !busy else { return }
        busy = true; status = "正在同步饮水卡…"
        defer { busy = false; waterSignedIn = water.hasLogin }
        do {
            if let phone {
                try await water.login(phone,code:code)
                var fresh = snapshot; fresh.clearWater(); save(fresh)
            }
            let (login,cents,rows) = try await water.read()
            var data = snapshot
            data.waterAccount = login.account
            data.record(.water,cents)
            if let rows { data.charges = rows }
            status = rows == nil ? "已更新余额，流水未能更新。" : "已更新饮水卡与流水。"
            save(data)
        } catch { status = error.campusMessage }
    }
    func sendCode(_ phone:String) async {
        guard !busy, Date() >= smsAllowed else { return }
        busy = true; defer { busy = false }
        do {
            smsAllowed = Date().addingTimeInterval(60)
            try await water.send(phone)
            status = "验证码已发送，短信可能需要几十秒到达。"
        } catch { status = error.campusMessage }
    }
    func forgetWater() {
        guard !busy else { return }
        do {
            try water.logout()
            var next = snapshot; next.clearWater()
            status = "已退出并清除本机水卡记录。"; waterSignedIn = false; save(next)
        } catch { status = error.campusMessage }
    }
}
