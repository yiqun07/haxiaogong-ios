import SwiftUI

// Keep a small edge handle while scrolling. The menu opens toward the middle of the screen.
struct AgendaTools: View {
    @AppStorage("campus.tools.right") private var right = true
    @AppStorage("campus.tools.height") private var fraction = 0.70
    @AppStorage("campus.hidden") private var hidden = ""
    @State private var expanded = false
    @GestureState private var offset: CGSize = .zero
    private func visible(_ id: String) -> Bool { !hidden.split(separator:",").contains(Substring("shortcut_" + id)) }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let x = right ? max(28,size.width - 28) : 28
            let y = min(max(28,size.height * fraction),max(28,size.height - 28))
            if expanded {
                Color.black.opacity(0.12).onTapGesture { expanded = false }
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        if visible("exams") { link("考试安排","pencil.and.list.clipboard") { CampusAcademicView(item:.exams) } }
                        if visible("study_room") { link("自习室","building.2") { CampusAcademicView(item:.rooms) } }
                        if visible("school_calendar") { link("学校校历","calendar") { CampusCalendar(url:CampusDirectory.bundled.entries.first { $0.id == "xl" }?.url) } }
                        if visible("free_slot") { link("共同空课","person.2") { FreeSlotsView() } }
                        if visible("focus") { link("番茄自习","timer") { FocusView() } }
                    }.padding(8)
                }
                .frame(width:170,height:min(238,max(100,size.height-14)))
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:20))
                .shadow(color:.black.opacity(0.13),radius:12,y:4)
                .position(x:right ? size.width-147 : 147, y:min(max(126,y),max(126,size.height-126)))
            }
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                Image(systemName:expanded ? "xmark" : "square.grid.2x2.fill")
                    .font(.headline).foregroundStyle(.white).frame(width:46,height:46)
                    .background(.teal,in:Circle()).shadow(color:.teal.opacity(0.25),radius:6,y:3)
            }
            .accessibilityLabel(expanded ? "收起日程工具" : "日程工具")
            .accessibilityIdentifier("agenda.tools")
            .accessibilityHint("可拖动到屏幕任意一侧")
            .simultaneousGesture(DragGesture(minimumDistance:10,coordinateSpace:.local)
                .updating($offset) { value,state,_ in state = value.translation }
                .onEnded { value in
                    expanded = false
                    withAnimation(.snappy) {
                        right = x + value.translation.width >= size.width/2
                        fraction = min(0.95,max(0.05,(y + value.translation.height)/max(1,size.height)))
                    }
                })
            .position(x:x+offset.width, y:y+offset.height)
        }
    }

    private func link<V:View>(_ label:String,_ symbol:String,@ViewBuilder page:()->V) -> some View {
        NavigationLink(destination:page()) {
            Label(label,systemImage:symbol).font(.subheadline.bold())
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).frame(height:44).contentShape(Rectangle())
        }
    }
}
