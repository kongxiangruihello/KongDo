import SwiftUI

// Retain the defaults keys of the three closest 6.1 accent colors.
enum Palette:String,CaseIterable {
    case jade="松石",ink="靛青",amber="赤陶"
    var name:String {
        switch self {case .jade:return "汝窑天青";case .ink:return "牛津雾蓝";case .amber:return "杏纸书香"}
    }
    var asset:String {
        switch self {case .jade:return "Celadon";case .ink:return "Oxford";case .amber:return "Ginkgo"}
    }
    var symbol:String {
        switch self {case .jade:return "books.vertical";case .ink:return "book";case .amber:return "leaf"}
    }
    private func color(_ jade:Int,_ ink:Int,_ amber:Int)->Color{
        let rgb = self == .jade ? jade:self == .ink ? ink:amber
        return Color(.sRGB,red:Double(rgb>>16)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255,opacity:1)
    }
    var tint:Color {color(0x32736A,0x345F94,0xA24C2C)}
    func accent(_ mode:ColorScheme)->Color {
        mode == .dark ? color(0x8AD5C5,0xA2C9FF,0xF5B58B):tint
    }
    func title(_ mode:ColorScheme)->Color{
        mode == .dark ? color(0xDEF4EC,0xE5EFFF,0xFFE8D4):color(0x193E38,0x193F70,0x59331F)
    }
    func paper(_ mode:ColorScheme)->Color{
        mode == .dark ? color(0x192423,0x19212E,0x27221F):color(0xFCFEFD,0xFAFCFF,0xFFFCF6)
    }
    func rail(_ mode:ColorScheme)->Color{
        mode == .dark ? color(0x12201E,0x121B2A,0x211B17):color(0xEAF4F0,0xEDF3FA,0xF8F1E7)
    }
    var radius:CGFloat {self == .ink ? 5:self == .jade ? 12:8}
}

private struct DeskThemeKey:EnvironmentKey {static let defaultValue=Palette.jade}
extension EnvironmentValues {
    var deskTheme:Palette {
        get{self[DeskThemeKey.self]}
        set{self[DeskThemeKey.self]=newValue}
    }
}

struct ThemeArt:View {
    let palette:Palette
    @Environment(\.colorScheme) private var mode
    var body:some View {
        Image(palette.asset).resizable().interpolation(.high).scaledToFit()
            .opacity(mode == .dark ? 0.72:1)
            .blendMode(mode == .dark ? .normal:.multiply)
            .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.25),.init(color:.black,location:1)],startPoint:.leading,endPoint:.trailing))
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
struct ThemeWash:View {
    let palette:Palette
    @Environment(\.colorScheme) private var mode
    var body:some View {
        palette.rail(mode).overlay(alignment:.trailing){
            ThemeArt(palette:palette).opacity(mode == .dark ? 0.12:0.27)
        }.clipped().allowsHitTesting(false)
    }
}
struct ThemeOptions:View {
    @Binding var palette:Palette
    @Environment(\.colorScheme) private var mode
    var body:some View {
        HStack(spacing:10){
            ForEach(Palette.allCases,id:\.self){p in
                Button{palette=p}label:{
                    VStack(spacing:0){
                        ThemeArt(palette:p).frame(height:44)
                        HStack(spacing:6){
                            Image(systemName:p==palette ? "checkmark.circle.fill":"circle")
                            Text(p.name).font(.folio(14))
                        }.frame(maxWidth:.infinity).padding(.vertical,8).background(p.rail(mode))
                    }.foregroundStyle(p.title(mode)).background(p.paper(mode))
                        .clipShape(RoundedRectangle(cornerRadius:9))
                        .overlay(RoundedRectangle(cornerRadius:9).stroke(p.accent(mode).opacity(p==palette ? 1:0.2),lineWidth:p==palette ? 2:1))
                }.buttonStyle(.plain).accessibilityLabel(p.name).accessibilityValue(p==palette ? "已选择":"未选择")
            }
        }.padding(.vertical,4)
    }
}

struct ThemeSurface:ViewModifier {
    @Environment(\.deskTheme) private var palette
    @Environment(\.colorScheme) private var mode
    func body(content:Content)->some View {
        let box=RoundedRectangle(cornerRadius:palette.radius,style:.continuous)
        content.background(palette.paper(mode),in:box)
            .overlay(box.stroke(palette.accent(mode).opacity(0.16),lineWidth:0.7).allowsHitTesting(false))
    }
}
