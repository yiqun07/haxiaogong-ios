import SwiftUI
import UserNotifications

typealias CampusJSON = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String { self[key] as? String ?? (self[key] as? NSNumber)?.stringValue ?? "" }
    func object(_ key: String) -> CampusJSON { self[key] as? CampusJSON ?? [:] }
    func rows(_ key: String) -> [CampusJSON] { self[key] as? [CampusJSON] ?? [] }
}
enum CampusError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}
extension Error {
    var campusMessage: String {
        if let error = self as? CampusError { return error.localizedDescription }
        if self is URLError { return "连接异常，请检查网络后重试。" }
        return "未能完成操作，请稍后重试。"
    }
}
final class SameOriginRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
final class CampusDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
@main
struct HaXiaoGongApp: App {
    @UIApplicationDelegateAdaptor(CampusDelegate.self) private var delegate
    @AppStorage("campus.theme") private var theme = "system"
    @StateObject private var wallet = CampusWallet()
    @StateObject private var focus = FocusStore()
    @Environment(\.scenePhase) private var phase
    @State private var path: [String] = []
    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $path) {
                CampusHome().navigationDestination(for: String.self) { page in
                    CampusShortcut(page: page)
                }
            }
            .environmentObject(wallet)
            .environmentObject(focus)
            .task(id: phase == .active && focus.engine.run?.since != nil) {
                guard phase == .active, focus.engine.run?.since != nil else { return }
                focus.tick(Date(),foreground:false)
                while !Task.isCancelled && focus.engine.run?.since != nil {
                    do { try await Task.sleep(for:.seconds(1)) } catch { break }
                    focus.tick(Date(),foreground:true)
                }
            }
            .tint(Color(red: 0.04, green: 0.52, blue: 0.60))
            .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
            .onOpenURL { url in
                guard url.scheme == "haxiaogong", url.host == "campus" else { return }
                let page = url.lastPathComponent
                if ["agenda","exams","timetable","focus","free"].contains(page) { path = [page] }
            }
        }
    }
}
