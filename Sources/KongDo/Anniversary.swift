import SwiftUI

struct Anniversary:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var day=Habit.key(Date())
    var annual=false
    var valid:Bool {Recess.date(day) != nil && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    func occurrence(_ now:Date)->Int {
        let today=Habit.key(now)
        guard annual,day<today else{return day}
        func key(_ year:Int)->Int {
            let k=year*10000+day%10000
            return k%10000==229 && Recess.date(k)==nil ? k-1:k
        }
        let candidate=key(today/10000)
        return candidate>=today ? candidate:key(today/10000+1)
    }
    func distance(_ now:Date)->String {
        let start=Civil.cal.startOfDay(for:now)
        guard let end=Recess.date(occurrence(now)),let n=Civil.cal.dateComponents([.day],from:start,to:end).day else{return "—"}
        if n==0 {return "今天"}
        return n>0 ? "还有 \(n) 天":"已过 \(-n) 天"
    }
}

extension Archive {
    var specialDays:[Anniversary]{anniversaries ?? []}
    var pinned:Anniversary? {specialDays.first{$0.id==pinnedDay}}
    var validDays:Bool {
        Set(specialDays.map(\.id)).count==specialDays.count && specialDays.allSatisfy{$0.valid} && (pinnedDay==nil || pinned != nil)
    }
    mutating func saveDay(_ value:Anniversary,pin:Bool){
        var list=specialDays
        if let i=list.firstIndex(where:{$0.id==value.id}) {list[i]=value}
        else {list.append(value)}
        anniversaries=list
        if pin {pinnedDay=value.id} else if pinnedDay==value.id {pinnedDay=nil}
    }
    mutating func removeDay(_ id:UUID){
        anniversaries=specialDays.filter{$0.id != id}
        if pinnedDay==id {pinnedDay=nil}
    }
}

struct DayRibbon:View {
    let entry:Anniversary
    let compact:Bool
    let action:()->Void
    var body:some View {
        TimelineView(.everyMinute){context in
            Button(action:action){
                HStack(spacing:10){
                    Image(systemName:"pin.fill").font(.system(size:compact ? 12:16)).foregroundStyle(Color.orange)
                    VStack(alignment:.leading,spacing:2){
                        Text(entry.name).font(compact ? .headline:.folio(18)).lineLimit(1)
                        Text(dayTitle(entry.occurrence(context.date))+(entry.annual ? " · 每年":"")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:3)
                    Text(entry.distance(context.date)).font(.system(size:compact ? 15:20,weight:.semibold)).monospacedDigit().foregroundStyle(Color.accentColor).fixedSize()
                }.padding(.horizontal,compact ? 14:20).frame(height:compact ? 50:65)
                    .background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:compact ? 0:12)).contentShape(Rectangle())
            }.buttonStyle(.plain).help("管理倒数纪念日")
        }
    }
}

struct DayManager:View {
    @ObservedObject var store:Store
    let close:()->Void
    var embedded=false
    var now=Date()
    private var ordered:[Anniversary]{
        let today=Habit.key(now)
        return store.data.specialDays.sorted{a,b in
            if a.id==b.id {return false}
            if a.id==store.data.pinnedDay {return true}
            if b.id==store.data.pinnedDay {return false}
            let x=a.occurrence(now),y=b.occurrence(now)
            if (x<today) != (y<today) {return x>=today}
            return x<today ? x>y:x<y
        }
    }
    @AppStorage("pinDaysInBar") private var inBar=false
    @State private var draft:Anniversary?
    @State private var pin=true
    @State private var removing=false
    @State private var failure=""
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text("倒数纪念日").font(.system(size:18,weight:.semibold))
                Spacer()
                if !embedded {Button("关闭",action:close)}
            }
            if let value=draft {
                editor(Binding(get:{draft ?? value},set:{draft=$0}))
            } else {
                Button("添加纪念日",systemImage:"plus"){pin=true;draft=Anniversary()}.buttonStyle(.borderedProminent)
                Toggle("菜单栏显示置顶天数",isOn:$inBar)
                Text("置顶后显示在弹窗和首页顶部。").font(.caption).foregroundStyle(.secondary)
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:12){
                        ForEach(ordered){d in
                            HStack{
                                Button{edit(d)}label:{
                                    VStack(alignment:.leading,spacing:4){
                                        Text(d.name).lineLimit(1).font(.headline)
                                        Text(dayTitle(d.occurrence(now))+(d.annual ? " · 每年":"")).font(.caption).foregroundStyle(.secondary)
                                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Text(d.distance(now)).font(.headline).foregroundStyle(Color.accentColor)
                                let active=store.data.pinnedDay==d.id
                                Button{
                                    var a=store.data;a.pinnedDay=active ? nil:d.id;save(a)
                                }label:{Image(systemName:active ? "pin.fill":"pin").foregroundStyle(active ? Color.orange:Color.secondary)}
                                .buttonStyle(.plain).help(active ? "取消置顶":"置顶")
                            }
                            Divider()
                        }
                    }
                }
            }
            if !failure.isEmpty {Text(failure).foregroundStyle(.red)}
        }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
    private func editor(_ item:Binding<Anniversary>)->some View {
        let value=item.wrappedValue
        return VStack(alignment:.leading,spacing:16){
            TextField("纪念日名称",text:item.name)
            DatePicker("日期",selection:Binding(get:{Recess.date(value.day) ?? Date()},set:{item.wrappedValue.day=Habit.key($0)}),displayedComponents:.date)
            Toggle("每年重复",isOn:item.annual)
            Toggle("置顶显示",isOn:$pin)
            Text(value.distance(Date())).font(.folio(22)).foregroundStyle(Color.accentColor)
            HStack{
                Button("取消"){draft=nil;removing=false}
                Spacer()
                Button("保存"){
                    var a=store.data
                    a.saveDay(value,pin:pin)
                    save(a)
                }.buttonStyle(.borderedProminent).disabled(!value.valid)
            }
            if store.data.specialDays.contains(where:{$0.id==value.id}){
                Divider()
                if removing {
                    HStack{
                        Button("保留"){removing=false}
                        Button("确认删除",role:.destructive){
                            var a=store.data;a.removeDay(value.id);save(a)
                        }
                    }
                } else {Button("删除纪念日",role:.destructive){removing=true}}
            }
        }
    }
    private func edit(_ d:Anniversary){draft=d;pin=store.data.pinnedDay==d.id;removing=false}
    private func save(_ archive:Archive){
        if store.commit(archive){draft=nil;failure="";removing=false}
        else {failure=store.message ?? "保存失败，请检查数据库。"}
    }
}

func anniversaryChecks()throws {
    let dec=Recess.date(20261231)!,jan=Recess.date(20270101)!
    let date=Anniversary(name:"开年",day:20270101)
    precondition(date.distance(dec)=="还有 1 天" && date.distance(jan)=="今天" && date.distance(Civil.plus(jan,2))=="已过 2 天")
    let leap=Anniversary(name:"闰日",day:20240229,annual:true)
    precondition(leap.occurrence(dec)==20270228 && leap.occurrence(Recess.date(20270301)!)==20280229)
    var source=Archive()
    source.saveDay(date,pin:true)
    source.saveDay(leap,pin:false)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(source)).validated()
    precondition(copy.pinned==date && copy.specialDays.count==2)
    var m=ArchiveMerge()
    let received=try m.combine(Archive(),Archive(),copy)
    precondition(received.pinned==date)
    source.removeDay(date.id)
    precondition(source.validDays && source.pinnedDay==nil)
    print("Anniversary checks passed: year boundary, leap years, pin, backup, sync and removal")
}
