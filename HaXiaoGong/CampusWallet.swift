import SwiftUI
import Charts
import WebKit

struct WalletTile: View {
    @EnvironmentObject var wallet: CampusWallet
    @AppStorage("campus.showAmounts") var show = false
    @AppStorage("campus.threshold") var threshold = 10
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Label("校园余额",systemImage:"wallet.pass.fill").font(.headline)
                Spacer()
                Image(systemName:"chevron.right").font(.footnote.bold())
            }
            if wallet.snapshot.current.isEmpty {
                Text("一卡通、校园网、水电与饮水卡").font(.subheadline)
            } else {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:93),alignment:.leading)],alignment:.leading,spacing:12) {
                    ForEach(WalletKind.allCases) { kind in
                        if let point = wallet.snapshot.current[kind] {
                            VStack(alignment:.leading,spacing:4) {
                                Text(kind.title).font(.caption).opacity(0.9)
                                Text(show ? Cash.label(point.cents) : "••••")
                                    .font(.headline.monospacedDigit()).privacySensitive()
                                if show && point.cents < threshold * 100 { Text("余额偏低").font(.caption.bold()).foregroundStyle(.yellow) }
                            }
                        }
                    }
                }
                Text("上次同步的记录").font(.caption).opacity(0.8)
            }
        }
        .padding(18).foregroundStyle(.white)
        .background(LinearGradient(colors:[Color(red:0.04,green:0.29,blue:0.43),Color(red:0,green:0.48,blue:0.5)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:21))
    }
}

struct WalletView: View {
    @EnvironmentObject private var wallet: CampusWallet
    @AppStorage("campus.showAmounts") private var show = false
    @AppStorage("campus.threshold") private var threshold = 10
    @State private var selected = WalletKind.card
    @State private var bill = "1"
    @State private var confirm = false
    @State private var copied = false
    @Environment(\.openURL) private var openURL
    private var data: WalletData { wallet.snapshot }
    var body: some View {
        List {
            Section {
                ForEach(WalletKind.allCases) { kind in
                    Button { selected = kind } label: {
                        HStack {
                            Image(systemName:kind.icon).frame(width:25).foregroundStyle(.teal)
                            VStack(alignment:.leading,spacing:3) {
                                Text(kind.title).font(.headline)
                                if let point = data.current[kind] {
                                    Text(point.time.formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary)
                                    if kind == .net && !data.netPackage.isEmpty { Text(data.netPackage).font(.caption2) }
                                }
                            }
                            Spacer()
                            if let point = data.current[kind] {
                                let low = point.cents < threshold * 100
                                VStack(alignment:.trailing) {
                                    Text(Cash.label(point.cents)).monospacedDigit().bold().privacySensitive()
                                    if low { Text("余额偏低").font(.caption2).foregroundStyle(.orange) }
                                }
                            } else { Text("未同步").font(.caption).foregroundStyle(.secondary) }
                            Image(systemName:selected == kind ? "chart.xyaxis.line" : "chevron.right").font(.caption).foregroundStyle(.teal)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            } footer: { Text("轻点项目查看趋势。只在你发起查询时刷新，未更新的金额保留上次同步时间。") }
            Section {
                NavigationLink("登录缴费平台并同步") { SchoolPayView() }
                NavigationLink("设置宿舍房间和水电项目") { RoomSettings() }
                NavigationLink("社慧通饮水卡与流水") { WaterView() }
                if !wallet.status.isEmpty { Text(wallet.status).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("只提供查询。如需缴费，请使用官方微信渠道。")
            }
            Section(selected.title + " · 余额趋势") { BalanceGraph(kind:selected).id(selected) }
            Section("校园账单") {
                Picker("账单状态",selection:$bill) {
                    Text("待缴费").tag("1"); Text("缴费中").tag("2"); Text("已完成").tag("3")
                }.pickerStyle(.segmented)
                if let items = data.bills[bill] {
                    if items.isEmpty { Text("暂无记录").foregroundStyle(.secondary) }
                    ForEach(items) { item in
                        LabeledContent { Text(Cash.label(item.amount)).monospacedDigit() }
                        label: { Text(item.title); Text(item.period) }
                    }
                } else { Text("请先在缴费平台同步").foregroundStyle(.secondary) }
                Button("复制公众号名并打开微信") {
                    UIPasteboard.general.string = "哈工大威海校微"
                    copied = true
                    openURL(URL(string:"weixin://")!)
                }
                if copied { Text("已复制「哈工大威海校微」，请在微信中搜索。").font(.caption) }
            }
            Section("本机设置") {
                Toggle("首页显示具体金额",isOn:$show)
                Stepper("低余额提示 · \(threshold) 元",value:$threshold,in:0...200,step:5)
                Button("清除本机校园余额与账单",role:.destructive) { confirm = true }.disabled(wallet.busy)
            }
        }.navigationTitle("校园余额")
        .confirmationDialog("清除余额、房间号与账单？饮水卡账号不受影响。",isPresented:$confirm) {
            Button("清除本机记录",role:.destructive) {
                var next = data; next.clearSchool(); wallet.status = ""; wallet.save(next)
            }
        }
    }
}

private struct RoomSettings: View {
    @EnvironmentObject var wallet: CampusWallet
    @Environment(\.dismiss) private var dismiss
    @State private var room = ""
    @State private var power = true
    @State private var hot = false
    var body: some View {
        Form {
            Section {
                TextField("例如 15#101",text:$room).textInputAutocapitalization(.characters).autocorrectionDisabled()
                Toggle("查询空调电费",isOn:$power)
                Toggle("查询十四公寓热水",isOn:$hot)
            } footer: {
                Text("仅填自己的房间，格式为楼号 # 房间号，可带分区字母。留空取消绑定。变更后需重新同步。")
            }
            Button("保存") {
                guard let value = Cash.room(room) else { return }
                var next = wallet.snapshot; next.changeRoom(value,power:power,hot:hot)
                wallet.save(next); dismiss()
            }.disabled(Cash.room(room) == nil || wallet.busy)
        }.navigationTitle("宿舍水电").onAppear {
            room = wallet.snapshot.room; power = wallet.snapshot.electricity; hot = wallet.snapshot.hotWater
        }
    }
}

private struct BalanceGraph: View {
    @EnvironmentObject var wallet: CampusWallet
    let kind:WalletKind
    @State private var days = 30
    @State private var mark:Date?
    @State private var reset = false
    private var points:[WalletPoint] {
        let data = wallet.snapshot
        var list = data.history[kind] ?? []
        if kind == .water, let current = data.current[.water], !data.charges.isEmpty {
            list = WaterCharge.history(data.charges,current:current)
        }
        return list.filter { $0.time > Date().addingTimeInterval(-Double(days)*86400) }
    }
    var body: some View {
        let rows = points
        Picker("时间范围",selection:$days) {
            ForEach([7,30,90,180,365],id:\.self) { Text("\($0)天").tag($0) }
        }.pickerStyle(.segmented)
        if rows.isEmpty { Text("暂无余额历史").foregroundStyle(.secondary) }
        else {
            Chart {
                ForEach(rows) { row in
                LineMark(x:.value("时间",row.time),y:.value("余额",Double(row.cents)/100)).foregroundStyle(.teal)
                PointMark(x:.value("时间",row.time),y:.value("余额",Double(row.cents)/100)).symbolSize(15).foregroundStyle(.teal)
                }
                if let mark { RuleMark(x:.value("选中时间",mark)).foregroundStyle(.secondary) }
            }.frame(height:155).chartXSelection(value:$mark)
            if let point = rows.min(by:{ abs($0.time.timeIntervalSince(mark ?? .now)) < abs($1.time.timeIntervalSince(mark ?? .now)) }) {
                LabeledContent(point.time.formatted(date:.abbreviated,time:.shortened),value:Cash.label(point.cents)).font(.caption)
            }
            if kind == .water { Text("历史余额按饮水卡流水推算。").font(.caption) }
            else {
                Button("清空这项趋势",role:.destructive) { reset = true }
                    .confirmationDialog("保留当前余额，删除历史曲线？",isPresented:$reset) {
                        Button("删除历史曲线",role:.destructive) {
                            var next = wallet.snapshot; next.history[kind] = nil; wallet.save(next)
                        }
                    }
            }
        }
    }
}

private struct WaterView: View {
    @EnvironmentObject private var wallet:CampusWallet
    @State private var phone = ""
    @State private var code = ""
    @State private var logout = false
    @State private var selected:Date?
    var body: some View {
        Form {
            Section {
                if wallet.waterSignedIn {
                    LabeledContent("社慧通",value:wallet.snapshot.waterAccount)
                    Button("同步水卡与流水") { Task { await wallet.syncWater() } }
                } else {
                    TextField("已注册的手机号",text:$phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    HStack {
                        TextField("短信验证码",text:$code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                        TimelineView(.periodic(from:.now,by:1)) { tick in
                            let delay = Int(ceil(wallet.smsAllowed.timeIntervalSince(tick.date)))
                            Button(delay > 0 ? "\(delay) 秒" : "获取验证码") { Task { await wallet.sendCode(phone) } }
                                .disabled(delay > 0 || !WaterClient.validPhone(phone))
                        }
                    }
                    Button("登录并同步饮水卡") {
                        Task { await wallet.syncWater(phone:phone,code:code); code = ""; if wallet.waterSignedIn { phone = "" } }
                    }.disabled(!WaterClient.validPhone(phone) || code.count < 4)
                }
                if wallet.busy { ProgressView() }
                if !wallet.status.isEmpty { Text(wallet.status).font(.footnote) }
            } footer: { Text("手机号与验证码仅用于社慧通登录。登录凭据存放于此设备的钥匙串。") }
            .disabled(wallet.busy)
            if let point = wallet.snapshot.current[.water] {
                Section("饮水卡余额") {
                    LabeledContent(point.time.formatted(date:.abbreviated,time:.shortened),value:Cash.label(point.cents))
                    BalanceGraph(kind:.water)
                }
                let months = WaterCharge.expenses(wallet.snapshot.charges)
                if !months.isEmpty {
                    Section("已读取流水 · 每月消费") {
                        Chart(months,id:\.month) { item in
                            BarMark(x:.value("月份",item.month,unit:.month),y:.value("支出",Double(item.cents)/100))
                                .foregroundStyle(.teal)
                        }.frame(height:145).chartXSelection(value:$selected)
                        if let selected, let value = months.first(where:{ Calendar.current.isDate($0.month,equalTo:selected,toGranularity:.month) }) {
                            LabeledContent(value.month.formatted(.dateTime.year().month()), value:Cash.label(value.cents))
                        }
                    }
                }
                Section("近期流水 · 最多 500 笔") {
                    if wallet.snapshot.charges.isEmpty { Text("暂无流水") }
                    ForEach(wallet.snapshot.charges) { row in
                        LabeledContent { Text(Cash.label(row.cents)).monospacedDigit() }
                        label: { Text(row.title); Text(row.time.formatted(date:.abbreviated,time:.shortened)) }
                    }
                }
            }
            if wallet.waterSignedIn || wallet.snapshot.current[.water] != nil {
                Button("退出社慧通",role:.destructive) { logout = true }.disabled(wallet.busy)
            }
        }.navigationTitle("社慧通饮水卡")
        .confirmationDialog("同时清除本机饮水卡余额和流水？",isPresented:$logout) {
            Button("退出并清除",role:.destructive) { wallet.forgetWater() }
        }
    }
}
