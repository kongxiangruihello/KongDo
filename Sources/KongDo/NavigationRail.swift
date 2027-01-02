import SwiftUI

struct NavigationRail:View {
    let current:Module
    @Binding var preference:Bool
    let automatic:Bool
    private var compact:Bool {preference || automatic}
    @Environment(\.colorScheme) private var mode
    let palette:Palette
    let reduce:Bool
    let navigate:(Module)->Void
    let commands:()->Void
    @AppStorage("railOrder") private var order=""
    @AppStorage("railHidden") private var hidden=""
    @State private var customize=false
    @State private var hover:Module?
    @State private var destination:Module?
    var body:some View {
        VStack(spacing:7){
            HStack(spacing:8){
                Image(systemName:palette.symbol).font(.system(size:23,weight:.regular)).foregroundStyle(palette.accent(mode))
                if !compact {Text("KongDo").font(.system(size:20,weight:.semibold,design:.serif))}
            }.frame(height:52)
            Button(action:commands){
                HStack(spacing:8){
                    Image(systemName:"command")
                    if !compact {Text("快速命令");Spacer();Text("⌘K").font(.caption).opacity(0.72)}
                }.padding(.horizontal,10).frame(maxWidth:.infinity).frame(height:32)
                    .background(palette.accent(mode).opacity(0.065),in:RoundedRectangle(cornerRadius:9))
            }.keyboardShortcut("k",modifiers:.command).help("快速命令 · ⌘K")
            ScrollViewReader{proxy in
                ScrollView(.vertical,showsIndicators:false){
                    VStack(spacing:4){
                        ForEach(Module.rail(order,hidden,current:current)){m in railItem(m).id(m)}
                    }
                }.onChange(of:current,initial:true){proxy.scrollTo(current,anchor:.center)}
            }.padding(.top,6)
            Button{customize=true}label:{
                HStack{
                    Image(systemName:"slider.horizontal.3")
                    if !compact {Text("自定义侧边栏");Spacer()}
                }.padding(.horizontal,10).frame(height:29)
            }.help("自定义侧边栏")
            Divider().overlay(.white.opacity(0.12))
            HStack{
                SettingsLink{
                    HStack{Image(systemName:"gearshape");if !compact {Text("设置")}}
                }.help("设置")
                if !compact {Spacer();collapse}
            }.padding(.horizontal,8).frame(height:31)
            if automatic {
                Menu{
                    ForEach(Module.allCases){m in Button(m.rawValue,systemImage:m.symbol){navigate(m)}}
                    Divider()
                    Button("始终使用精简导航"){preference=true}
                }label:{Image(systemName:"list.bullet").frame(width:30,height:30)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).help("窗口较窄，已自动精简导航。放宽窗口即可恢复。")
            } else if compact {collapse.frame(height:30)}
        }.padding(.horizontal,compact ? 7:11).padding(.vertical,10).frame(width:compact ? 58:168)
            .foregroundStyle(palette.title(mode)).buttonStyle(.plain)
            .background(palette.rail(mode))
            .overlay(alignment:.trailing){Rectangle().fill(palette.accent(mode).opacity(0.12)).frame(width:1)}
            .sheet(isPresented:$customize){RailLayout(order:$order,hidden:$hidden)}
    }
    private var collapse:some View {
        Button{preference.toggle()}label:{Image(systemName:compact ? "chevron.right.2":"chevron.left.2").frame(width:24,height:24)}
            .help(compact ? "展开导航":"精简导航")
    }
    private func railItem(_ m:Module)->some View {
        let active=current==m
        return Button{navigate(m)}label:{
            HStack(spacing:9){
                Image(systemName:m.symbol).symbolVariant(active ? .fill:.none).font(.system(size:16,weight:active ? .semibold:.regular)).frame(width:20)
                if !compact {
                    Text(m.rawValue).font(.system(size:14,weight:active ? .semibold:.regular)).lineLimit(1)
                    Spacer(minLength:0)
                    Text("⌘"+String(m.shortcut).uppercased()).font(.system(size:10)).opacity(hover==m ? 0.95:0.52)
                }
            }.padding(.horizontal,compact ? 0:10).frame(maxWidth:.infinity).frame(height:39)
                .foregroundStyle(active ? palette.accent(mode):palette.title(mode).opacity(0.92))
                .background(active ? palette.accent(mode).opacity(0.15):hover==m ? palette.accent(mode).opacity(0.075):.clear,in:RoundedRectangle(cornerRadius:9))
                .overlay(alignment:.leading){if active {Capsule().fill(palette.accent(mode)).frame(width:3,height:18)}}
                .contentShape(Rectangle())
        }.help(m.rawValue+" · ⌘"+String(m.shortcut).uppercased()+" · 拖动到目标上方排序").accessibilityLabel(m.rawValue)
            .draggable("kongdo.module."+m.rawValue){Label(m.rawValue,systemImage:m.symbol).padding(10)}
            .overlay(alignment:.top){
                if destination==m {Capsule().fill(palette.accent(mode)).frame(height:2).allowsHitTesting(false)}
            }
            .dropDestination(for:String.self){values,_ in
                let prefix="kongdo.module."
                guard values.count==1,let raw=values.first,raw.hasPrefix(prefix),
                      let source=Module(rawValue:String(raw.dropFirst(prefix.count))),source != m else{return false}
                order=Module.moving(source,before:m,in:order)
                return true
            } isTargeted:{over in
                if over {destination=m}else if destination==m {destination=nil}
            }
            .onHover{hover=$0 ? m:nil}
            .animation(reduce ? nil:.easeOut(duration:0.14),value:active)
    }
}
