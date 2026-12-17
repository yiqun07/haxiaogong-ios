// macOS: swift Tests/PortalWebKit.swift from the project directory.
// Load an offline fixture in ephemeral WebKit. All network requests are blocked by CSP.
import AppKit
import WebKit

let html = """
<!doctype html>
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
<body>校园服务 购物车 我的<script>
window.requests = 0;
window["webpackJsonpnew-react"] = {push: ([,modules,[[name]]])=>{
  const post = async (url,fields) => {
    window.requests++;
    if(url.endsWith("/queryBill")) return {data:{code:'S',bill_list:[]}};
    return {data:{code:'30300000',datajson:{deviceInfo:[{infos:[{key:"money",keyValue:0}]}]}}};
  };
  modules[name]({}, {}, {c:{p:{exports:{b:post}}},m:{p:function(){return 'requestSiteDomain'}}});
}};
</script></body>
"""
let source = try String(contentsOfFile:"HaXiaoGong/Web/Campus/balances.js",encoding:.utf8)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let web = WKWebView(frame:.init(x:0,y:0,width:390,height:844),configuration:config)
    web.loadHTMLString(html,baseURL:URL(string:"https://hebgydxwh.mp.sinojy.cn/")!)
    do {
        repeat { try await Task.sleep(nanoseconds:100_000_000) } while web.isLoading
        func run(_ action: String, expected: String) async throws -> [String:Any] {
            let options = ["action":action, "student":"demoA","id":"17","room":""]
            let value = try await web.callAsyncJavaScript(source,arguments:["options":options],in:nil,contentWorld:.page)
            guard let text = value as? String,
                  let result = try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any],
                  result["state"] as? String == expected else { print("FAIL",action,expected); exit(1) }
            return result
        }
        _ = try await web.evaluateJavaScript("""
        void setTimeout(()=>sessionStorage.setItem("userBaseInfo",JSON.stringify({payUserNO:"demoA",userInfoId:17})),450)
        """)
        _ = try await run("prepare",expected:"ready")
        let result = try await run("sync",expected:"ok")
        _ = try await run("verify",expected:"verified")
        let count = try await web.evaluateJavaScript("window.requests")
        guard count as? Int == 4, (result["balances"] as? [String:String])?["card"] == "0" else { exit(2) }
        _ = try await web.evaluateJavaScript("sessionStorage.clear()")
        _ = try await run("verify",expected:"changed")
        print("PASS WebKit page world, delayed session, data bridge, 4 read-only calls, zero balance, logout")
        exit(0)
    } catch { print("FAIL WebKit",error); exit(3) }
}
DispatchQueue.main.asyncAfter(deadline:.now()+18) { print("FAIL WebKit timeout"); exit(4) }
app.run()
