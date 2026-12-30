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
            RoundedRectangle(cornerRadius:1).fill(Color(red:0.72,green:0.26,blue:0.18)).frame(width:3,height:31)
            VStack(alignment:.leading,spacing:1){
                Text(subtitle).font(.system(size:9,weight:.medium,design:.serif)).tracking(2).foregroundStyle(.secondary)
                Text(title).font(.folio(23)).lineLimit(1)
            }
        }.fixedSize()
    }
}
