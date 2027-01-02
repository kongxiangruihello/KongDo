import SwiftUI

struct Habits:View {
    @ObservedObject var store:Store
    @ObservedObject var notices=HabitNotices.shared
    @State private var selection:UUID?
    @State private var edit:Habit?
    @State private var archived=false
    @State private var now=Date()
    @AppStorage("appearance") private var appearance=0
    var list:[Habit]{(store.data.habits ?? []).filter{$0.archived==archived}}
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:16){
                HStack {
                    StudyHeading("习惯","RITUALS")
                    Spacer()
                    Button{edit=Habit()}label:{Image(systemName:"plus.circle.fill").font(.title2)}.buttonStyle(.plain).help("新建习惯")
                }.studyHeader()
                Picker("状态",selection:$archived){
                    Text("进行中").tag(false)
                    Text("已归档").tag(true)
                }.labelsHidden().pickerStyle(.segmented).padding(.horizontal,12)
                ScrollView{
                    LazyVStack(spacing:7){
                        ForEach(list){h in
                            Button{selection=h.id}label:{
                                HStack{
                                    Circle().fill(tones[h.color]).frame(width:10,height:10)
                                    VStack(alignment:.leading,spacing:4){
                                        Text(h.name).font(.headline).lineLimit(2)
                                        Text("\(h.rhythm.rawValue) · \(h.target) \(h.unit)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if h.byFocus || h.countsRounds {Image(systemName:"timer").foregroundStyle(.secondary)}
                                }.padding(12).background((selection ?? list.first?.id)==h.id ? tones[h.color].opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:10))
                            }.buttonStyle(.plain)
                            .contextMenu{HabitSkipActions(store:store,habit:h,day:Civil.cal.startOfDay(for:now))}
                        }
                    }.padding(.horizontal,9)
                }
                if !notices.message.isEmpty {Text(notices.message).foregroundStyle(.orange).padding()}
            }.frame(width:218).padding(.bottom,14).background(.regularMaterial)
            Divider()
            if let h=list.first(where:{$0.id==selection}) ?? list.first {
                HabitPage(store:store,stats:HabitStats(h,store.book.history,now:now),edit:{edit=h}).id(h.id)
            } else {
                VStack(spacing:18){
                    Image(systemName:"leaf").font(.system(size:58,weight:.light)).foregroundStyle(Color.accentColor)
                    Text(archived ? "还没有归档的习惯":"从一个小目标开始").font(.title.bold())
                    if !archived {
                        Text("每天阅读 30 分钟，或每周游泳 2 次").foregroundStyle(.secondary)
                        Button("新建习惯"){edit=Habit()}.buttonStyle(.borderedProminent)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(minWidth:940,minHeight:680)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){v in if !Civil.cal.isDate(v,inSameDayAs:now){now=v}}
        .onChange(of:store.searchTarget,initial:true){
            if let h=store.data.habits?.first(where:{$0.id==store.searchTarget}) {archived=h.archived;selection=h.id;store.searchTarget=nil}
        }
        .sheet(item:$edit){h in
            HabitEditor(habit:h,existing:store.data.habits?.contains(where:{$0.id==h.id})==true){value in
                var all=store.data.habits ?? []
                if let i=all.firstIndex(where:{$0.id==value.id}){all[i]=value}
                else {all.append(value)}
                store.data.habits=all
                selection=value.id
                archived=value.archived
            }
        }
    }
}
struct HabitEditor:View {
    @State var habit:Habit
    let existing:Bool
    let save:(Habit)->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            Text(existing ? "编辑习惯":"新建习惯").font(.title2.bold())
            Form {
                TextField("名称",text:$habit.name,prompt:Text("例如，研读经典"))
                DatePicker("开始日期",selection:$habit.start,in:Date(timeIntervalSince1970:0)...Date(),displayedComponents:.date)
                Picker("周期",selection:$habit.rhythm){
                    ForEach(Rhythm.allCases,id:\.self){r in Text(r.rawValue).tag(r)}
                }.pickerStyle(.segmented)
                if habit.rhythm == .chosen {
                    HStack{
                        ForEach(1...7,id:\.self){d in
                            Button(Habit.labels[d-1]){
                                if habit.weekdays.contains(d) {habit.weekdays.remove(d)} else {habit.weekdays.insert(d)}
                            }.buttonStyle(.borderedProminent).tint(habit.weekdays.contains(d) ? Color.accentColor:.gray)
                        }
                    }
                }
                TextField(habit.rhythm == .weekly ? "每周累计目标":"每日目标",value:$habit.target,format:.number)
                Toggle("累计关联的专注分钟",isOn:$habit.byFocus).onChange(of:habit.byFocus){if habit.byFocus {habit.unit="分钟"}}
                TextField("单位",text:$habit.unit,prompt:Text("次、页、字、分钟")).disabled(habit.byFocus)
                Text("番茄钟 · "+habit.focusHint(.tomato)).font(.caption).foregroundStyle(.secondary)
                HStack {
                    ForEach(tones.indices,id:\.self){i in
                        Button{habit.color=i}label:{Circle().fill(tones[i]).frame(width:24,height:24).overlay{if habit.color==i {Image(systemName:"checkmark").foregroundStyle(.white)}}}.buttonStyle(.plain)
                    }
                }
                Toggle("定时提醒",isOn:Binding(get:{habit.reminder != nil},set:{habit.reminder=$0 ? 540:nil}))
                if let minutes=habit.reminder {
                    DatePicker("提醒时间",selection:Binding(get:{
                        Civil.cal.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:Date()) ?? Date()
                    },set:{v in habit.reminder=Civil.cal.component(.hour,from:v)*60+Civil.cal.component(.minute,from:v)}),displayedComponents:.hourAndMinute)
                    Text(habit.rhythm == .chosen ? "仅在所选星期提醒":"每天定时提醒，包括已达标日期").font(.caption)
                }
                if existing {Text("修改目标、周期或专注关联后，历史统计会按新规则重算。修改单位不会换算旧数值。").font(.caption).foregroundStyle(.secondary)}
            }.formStyle(.grouped)
            HStack {
                if existing {
                    Button(habit.archived ? "恢复习惯":"归档习惯"){habit.archived.toggle();habit.archivedOn=habit.archived ? Date():nil;save(habit);dismiss()}
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    habit.start=Civil.cal.startOfDay(for:habit.start)
                    if habit.rhythm != .chosen && habit.weekdays.isEmpty {habit.weekdays=[1,2,3,4,5]}
                    save(habit);dismiss()
                }.keyboardShortcut(.defaultAction).disabled(habit.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || habit.unit.isEmpty || !(1...1000000).contains(habit.target) || (habit.rhythm == .chosen && habit.weekdays.isEmpty))
            }
        }.padding(18).frame(width:470,height:610)
    }
}
