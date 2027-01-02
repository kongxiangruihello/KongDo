import SwiftUI

extension Font {
    static func folio(_ size:CGFloat)->Font { .custom("SongtiSC-Bold",size:size) }
}
struct StudyPaper:View {
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let light=scheme == .light
        return LinearGradient(colors:light ?
            [Color(red:0.976,green:0.968,blue:0.939),Color(red:0.946,green:0.948,blue:0.926)] :
            [Color(red:0.095,green:0.125,blue:0.13),Color(red:0.08,green:0.09,blue:0.102)],
            startPoint:.topLeading,endPoint:.bottomTrailing)
    }
}

struct MountainScroll:View {
    let tint:Color
    var body:some View {
        Canvas{ctx,size in
            let w=size.width,h=size.height
            let pine=Color(red:0.045,green:0.165,blue:0.18)
            let moon=CGRect(x:w*0.64-h*0.18,y:h*0.14,width:h*0.36,height:h*0.36)
            ctx.fill(Path(ellipseIn:moon),with:.color(Color(red:1,green:0.83,blue:0.61).opacity(0.94)))
            for layer in 0..<5 {
                let n=CGFloat(layer)
                var ridge=Path()
                ridge.move(to:CGPoint(x:0,y:h))
                for step in 0...360 {
                    let x=CGFloat(step)/360
                    let crest=sin(x*21+n*1.8)*0.09+sin(x*48-n*2)*0.032
                    let detail=sin(x*105+n)*0.012+sin(x*211+n*6)*0.008
                    let y=h*(0.49+n*0.112+crest+detail)
                    ridge.addLine(to:CGPoint(x:w*x,y:y))
                }
                ridge.addLine(to:CGPoint(x:w,y:h))
                ridge.closeSubpath()
                let shade=layer<2 ? Color.white.opacity(0.18):pine.opacity(0.52)
                ctx.fill(ridge,with:.linearGradient(Gradient(colors:[shade,layer<2 ? .clear:pine]),startPoint:CGPoint(x:0,y:h*0.38),endPoint:CGPoint(x:0,y:h)))
                ctx.stroke(ridge,with:.color(.white.opacity(0.16)),lineWidth:0.65)
            }
            for i in 0..<4 {
                let x=w*0.53+CGFloat(i)*14
                let y=h*0.27+CGFloat([3,-5,1,8][i])
                var bird=Path()
                bird.move(to:CGPoint(x:x-5,y:y-2))
                bird.addQuadCurve(to:CGPoint(x:x,y:y+1),control:CGPoint(x:x-2,y:y-2))
                bird.addQuadCurve(to:CGPoint(x:x+5,y:y-3),control:CGPoint(x:x+1,y:y-3))
                ctx.stroke(bird,with:.color(.white.opacity(0.8)),lineWidth:1)
            }
        }
        .overlay{Shoreline()}
        .background(LinearGradient(colors:[tint,tint.opacity(0.5),Color(red:0.55,green:0.68,blue:0.63)],startPoint:.leading,endPoint:.trailing))
        .background(Color(red:0.08,green:0.21,blue:0.24))
        .overlay(LinearGradient(stops:[
            .init(color:.black.opacity(0.55),location:0),
            .init(color:.black.opacity(0.37),location:0.38),
            .init(color:.clear,location:0.6),
            .init(color:.black.opacity(0.58),location:1)
        ],startPoint:.leading,endPoint:.trailing))
        .accessibilityHidden(true)
    }
}

struct StudyHeading:View {
    let title:String
    let subtitle:String
    init(_ title:String,_ subtitle:String){self.title=title;self.subtitle=subtitle}
    var body:some View {
        HStack(spacing:11){
            HStack(spacing:3){
                Rectangle().fill(Color.accentColor).frame(width:3,height:34)
                Rectangle().fill(Color(red:0.67,green:0.36,blue:0.19)).frame(width:1,height:34)
            }
            VStack(alignment:.leading,spacing:1){
                Text(subtitle).font(.system(size:10,weight:.semibold,design:.serif)).tracking(1.9).foregroundStyle(.secondary)
                Text(title).font(.folio(23)).lineLimit(1).minimumScaleFactor(0.83)
            }
        }.fixedSize(horizontal:false,vertical:true).layoutPriority(1)
            .accessibilityElement(children:.ignore).accessibilityLabel(title).help(title)
    }
}

struct Shoreline:View {
    var body:some View {
        Canvas{ctx,size in
            let h=size.height,w=size.width
            let ink=Color(red:0.036,green:0.135,blue:0.155)
            let water=CGRect(x:0,y:h*0.78,width:w,height:h*0.22)
            ctx.fill(Path(water),with:.linearGradient(Gradient(colors:[.white.opacity(0.26),ink.opacity(0.4)]),startPoint:CGPoint(x:0,y:h*0.78),endPoint:CGPoint(x:0,y:h)))
            for i in 0..<34 {
                let f=CGFloat(i)
                let x=w*0.64+sin(f*8)*h*0.11
                let y=h*(0.79+f*0.0058)
                let line=CGRect(x:x,y:y,width:3+abs(cos(f*7))*h*0.17,height:0.75)
                ctx.fill(Path(line),with:.color(.yellow.opacity(0.29)))
            }
            var bank=Path()
            bank.move(to:CGPoint(x:w*0.69,y:h*0.88))
            bank.addQuadCurve(to:CGPoint(x:w,y:h*0.60),control:CGPoint(x:w*0.83,y:h*0.76))
            bank.addLine(to:CGPoint(x:w,y:h))
            bank.addLine(to:CGPoint(x:w*0.89,y:h))
            bank.closeSubpath()
            ctx.fill(bank,with:.color(ink.opacity(0.86)))
            let x=w*0.756,y=h*0.802
            let s=min(h/170,w/980)
            for i in [-11,-6,6,11] {
                ctx.fill(Path(CGRect(x:x+CGFloat(i)*s,y:y-14*s,width:1.6*s,height:16*s)),with:.color(ink))
            }
            var roof=Path()
            roof.move(to:CGPoint(x:x-21*s,y:y-17*s))
            roof.addQuadCurve(to:CGPoint(x:x,y:y-27*s),control:CGPoint(x:x-12*s,y:y-12*s))
            roof.addQuadCurve(to:CGPoint(x:x+21*s,y:y-17*s),control:CGPoint(x:x+12*s,y:y-12*s))
            roof.addQuadCurve(to:CGPoint(x:x-21*s,y:y-17*s),control:CGPoint(x:x,y:y-9*s))
            ctx.fill(roof,with:.color(ink))
            ctx.fill(Path(CGRect(x:x-17*s,y:y-2*s,width:34*s,height:3*s)),with:.color(ink))
        }.allowsHitTesting(false).accessibilityHidden(true)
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
            .background(LinearGradient(colors:[Color.accentColor.opacity(0.065),Color(nsColor:.controlBackgroundColor).opacity(0.48)],startPoint:.leading,endPoint:.trailing))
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
        self.background(Color(nsColor:.controlBackgroundColor).opacity(0.90),in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Color.accentColor.opacity(0.15),lineWidth:0.8).allowsHitTesting(false))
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
