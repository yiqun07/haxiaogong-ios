import AppIntents
import SwiftUI
import WidgetKit

enum CampusWidgetSlot: Int, AppEnum {
    case one = 1, two, three
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "小组件方案"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .one: "方案一", .two: "方案二", .three: "方案三"
    ]
}

struct CampusWidgetOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "哈小工日程"
    static let description = IntentDescription("显示哈小工的日程、考试或手动指定的倒计时。")
    @Parameter(title: "方案", default: .one)
    var slot: CampusWidgetSlot
    @Parameter(title: "单独指定事项")
    var event: String?
    @Parameter(title: "单独指定时间")
    var eventDate: Date?
}

struct CampusWidgetEntry: TimelineEntry {
    let date: Date
    let style: CampusWidgetStyle
    let events: [CampusWidgetEvent]
}

struct CampusWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CampusWidgetEntry {
        CampusWidgetEntry(date: .now, style: .init(), events: [
            CampusWidgetEvent(id: UUID(), name: "课程报告", time: .now.addingTimeInterval(86400))
        ])
    }
    func snapshot(for configuration: CampusWidgetOptions, in context: Context) async -> CampusWidgetEntry {
        entry(configuration)
    }
    func timeline(for configuration: CampusWidgetOptions, in context: Context) async -> Timeline<CampusWidgetEntry> {
        let current = entry(configuration)
        let next = current.events.flatMap { [$0.time,$0.end].compactMap { $0 } }.filter { $0 > current.date }.min()
        let midnight = Calendar.current.startOfDay(for:current.date).addingTimeInterval(86400)
        let refresh = min(next ?? midnight, midnight)
        return Timeline(entries: [current], policy: .after(refresh.addingTimeInterval(1)))
    }
    private func entry(_ options: CampusWidgetOptions) -> CampusWidgetEntry {
        let date = Date()
        let style = CampusWidgetStore.style(slot: options.slot.rawValue)
        let imported = CampusWidgetStore.items(style,now:date)
        let events: [CampusWidgetEvent]
        if let event = options.event, let time = options.eventDate, !event.isEmpty {
            events = [CampusWidgetEvent(id: UUID(), name: event, time: time)]
        } else { events = imported }
        return CampusWidgetEntry(date: date, style: style, events: events)
    }
}

@main
struct CampusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "CampusAgenda", intent: CampusWidgetOptions.self, provider: CampusWidgetProvider()) { entry in
            let colors: [Color] = [.teal, .indigo, .orange, .pink]
            let tint = colors[min(max(entry.style.color, 0), colors.count - 1)]
            WidgetBody(entry:entry,tint:tint)
                .environment(\.font, entry.style.serif ? .system(.body,design:.serif) : .body)
                .foregroundStyle(entry.style.theme == 2 ? Color.white : entry.style.theme == 1 ? .black : .primary)
                .containerBackground(for:.widget) {
                    ZStack {
                        if entry.style.theme == 2 { Color.black }
                        else if entry.style.theme == 1 { Color.white }
                        else if entry.style.theme == 3 { Rectangle().fill(.thinMaterial) }
                        tint.opacity(entry.style.opacity)
                    }
                }.widgetURL(URL(string:"haxiaogong://campus/"+entry.style.path))
        }
        .configurationDisplayName("哈小工日程")
        .description("汇总日程、考试和课程，或显示倒计时。")
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
    }
}

private struct WidgetBody:View {
    @Environment(\.widgetFamily) var size
    let entry:CampusWidgetEntry
    let tint:Color
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            Label(entry.style.title,systemImage:entry.style.content == 1 ? "pencil.and.list.clipboard" : "calendar")
                .font(.system(.caption,design:entry.style.serif ? .serif : .default,weight:.bold)).lineLimit(1)
            if let first = entry.events.first {
                if entry.style.layout == 0 {
                    Text(first.name).font(.headline).lineLimit(2)
                    if first.time <= entry.date, let end = first.end, end > entry.date {
                        Text("进行中").font(.caption.bold())
                        Text(end,style:.timer).monospacedDigit()
                    } else { Text(first.time,style:.relative).font(.title3.monospacedDigit()) }
                    Text(first.time,format:.dateTime.month().day().hour().minute()).font(.caption2)
                } else {
                    ForEach(entry.events.prefix(size == .systemLarge ? 9 : 3)) { item in
                        HStack(spacing:5) {
                            Capsule().fill(tint).frame(width:3)
                            Text(item.name).lineLimit(1)
                            Spacer(minLength:0)
                            if item.time <= entry.date { Text("进行中") }
                            else { Text(item.time,format:.dateTime.weekday().hour().minute()) }
                        }.font(.caption2).fixedSize(horizontal:false,vertical:true)
                    }
                }
            } else { Text("暂无近期事项").font(.caption) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).privacySensitive()
    }
}
