import SwiftUI

extension Font {
    static func folio(_ size:CGFloat)->Font { .custom("SongtiSC-Bold",size:size) }
}
struct StudyPaper:View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.deskTheme) private var theme
    var body:some View {theme.paper(scheme)}
}

struct StudyHeading:View {
    let title:String
    let subtitle:String
    @Environment(\.deskTheme) private var theme
    @Environment(\.colorScheme) private var mode
    init(_ title:String,_ subtitle:String){self.title=title;self.subtitle=subtitle}
    var body:some View {
        HStack(spacing:8){
            if theme == .ink {Rectangle().fill(theme.accent(mode)).frame(width:2,height:35)}
            if theme == .amber {Image(systemName:"leaf").font(.body).foregroundStyle(theme.accent(mode))}
            VStack(alignment:.leading,spacing:2){
                Text(title).font(.folio(22)).tracking(theme == .jade ? 1:0).lineLimit(1).minimumScaleFactor(0.83)
                if theme == .ink {
                    Text(subtitle).font(.system(size:10,weight:.medium,design:.serif)).tracking(1.3)
                }
            }
        }.foregroundStyle(theme.title(mode)).frame(minHeight:40)
            .fixedSize(horizontal:false,vertical:true).layoutPriority(1)
            .accessibilityElement(children:.ignore).accessibilityLabel(title).help(title)
    }
}

struct TaskMasthead:View {
    @Binding var task:Todo
    let toggle:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Image(systemName:task.termID != nil ? "graduationcap":task.pages != nil ? "book":"square.and.pencil")
                Text(task.termID != nil ? "课程":task.pages != nil ? "文献":"任务").font(.folio(16))
                Spacer()
                if task.priority<4 {Text("P\(task.priority)").font(.caption.bold()).foregroundStyle(.orange)}
                if let date=task.completed {Text(date.formatted(date:.abbreviated,time:.shortened)).font(.caption)}
            }.foregroundStyle(.secondary)
            HStack(alignment:.top,spacing:10){
                Button(action:toggle){
                    Image(systemName:task.completed==nil ? "circle":"checkmark.circle.fill").font(.title2).foregroundStyle(Color.accentColor)
                }.buttonStyle(.plain).help(task.completed==nil ? "标记完成":"重新打开")
                TextField("任务标题",text:$task.title,axis:.vertical).font(.folio(21)).textFieldStyle(.plain).lineLimit(1...3)
            }
            if !task.steps.isEmpty {
                let count=task.steps.filter{$0.done}.count
                HStack{
                    ProgressView(value:Double(count),total:Double(task.steps.count))
                    Text("\(count) / \(task.steps.count)").monospacedDigit().font(.caption)
                }
            }
        }.padding(16).background(Color.accentColor.opacity(0.06))
    }
}

extension View {
    func studyHeader()->some View {
        self.font(.system(size:14,weight:.medium)).controlSize(.regular)
            .buttonBorderShape(.roundedRectangle(radius:8))
            .padding(.horizontal,20).padding(.vertical,13)
            .background(StudyPaper())
            .overlay(alignment:.bottom){Rectangle().fill(Color.accentColor.opacity(0.13)).frame(height:1)}
    }
}

struct DeskWidth:Equatable {
    let automatic:Bool
    let narrow:Bool
    init(_ width:CGFloat,compact:Bool,immersive:Bool=false){
        automatic=width<1180 && !compact && !immersive
        let rail:CGFloat=immersive ? 0:(automatic || compact ? 59:169)
        narrow=width-rail<1030
    }
}
private struct NarrowDeskKey:EnvironmentKey {static let defaultValue=false}
extension EnvironmentValues {
    var narrowDesk:Bool {
        get{self[NarrowDeskKey.self]}
        set{self[NarrowDeskKey.self]=newValue}
    }
}
extension View {
    func studySurface()->some View {
        modifier(ThemeSurface())
    }
    func studyPanel()->some View {
        self.padding(17).frame(maxWidth:.infinity,alignment:.leading).studySurface()
    }
}
struct DeskActionLabel:LabelStyle {
    let short:Bool
    func makeBody(configuration:Configuration)->some View {
        if short {configuration.icon.frame(width:20,height:18)}
        else {HStack(spacing:6){configuration.icon;configuration.title}}
    }
}

private struct DeskDrop:ViewModifier {
    let tint:Color
    let receive:([String],CGPoint)->Bool
    @State private var targeted=false
    func body(content:Content)->some View {
        content.overlay{
            if targeted {
                RoundedRectangle(cornerRadius:14,style:.continuous)
                    .stroke(tint,lineWidth:2).allowsHitTesting(false)
            }
        }.dropDestination(for:String.self,action:receive,isTargeted:{targeted=$0})
    }
}
extension View {
    func deskDrop(_ tint:Color,_ receive:@escaping ([String],CGPoint)->Bool)->some View{
        modifier(DeskDrop(tint:tint,receive:receive))
    }
}
