import SwiftUI
import UniformTypeIdentifiers

struct PortfolioPage:View {
    @ObservedObject var store:Store
    @AppStorage("palette") private var palette=Palette.jade
    @AppStorage("teachingUnit") private var unit=45
    @State private var mode=0
    @State private var filter:OutputType?
    @State private var query=""
    @State private var year=Civil.cal.component(.year,from:Date())
    @State private var academicYear=TeachingLoad.schoolYear(Date())
    @State private var creditFilter=0
    @State private var selection:UUID?
    @State private var record:OutputRecord?
    @State private var editing:AppointmentPlan?
    private var plans:[AppointmentPlan]{store.data.registry.plans}
    private var plan:AppointmentPlan? {plans.first{$0.id==selection} ?? plans.first}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Picker("成果视图",selection:$mode){
                    Text("全部档案").tag(0)
                    Text("聘期考核").tag(1)
                    Text("自然年").tag(2)
                    Text("学年").tag(3)
                }.pickerStyle(.segmented).labelsHidden().frame(width:385)
                Spacer()
                if mode==1 {Button("新增聘期"){editing=AppointmentPlan()}}
                Menu("登记成果"){
                    ForEach(OutputOption.options){option in
                        Button(option.id){record=option.draft()}
                    }
                }.fixedSize().menuStyle(.borderlessButton).padding(.horizontal,12).padding(.vertical,6)
                    .background(palette.tint.opacity(0.12),in:Capsule())
            }
            if mode==0 {library}
            else if mode==1 && plans.isEmpty {
                ContentUnavailableView("尚未设置聘期",systemImage:"calendar.badge.plus",description:Text("点击「新增聘期」，设置起止日期与各类成果目标。"))
            } else {reportView}
        }.padding(20)
        .sheet(item:$record){value in OutputEditor(store:store,value:value)}
        .sheet(item:$editing){value in PlanEditor(store:store,value:value){selection=$0}}
        .onChange(of:store.searchTarget,initial:true){
            if let r=store.data.records.first(where:{$0.id==store.searchTarget}){
                mode=0;filter=nil;creditFilter=0;query="";record=r;store.searchTarget=nil
            }
        }
    }
    private var library:some View {
        let found=store.data.records.filter{r in
            (creditFilter==0 || r.credited==(creditFilter==1)) && (filter==nil || r.kind==filter) && (query.isEmpty || r.searchText.localizedStandardContains(query))
        }.sorted{$0.day>$1.day}
        return VStack(spacing:14){
            HStack{
                Picker("筛选",selection:$filter){
                    Text("全部").tag(nil as OutputType?)
                    ForEach(OutputType.allCases,id:\.self){k in Text(k.rawValue).tag(Optional(k))}
                }.labelsHidden().pickerStyle(.menu).frame(width:155)
                Picker("统计状态",selection:$creditFilter){
                    Text("全部").tag(0);Text("已计入").tag(1);Text("仅跟踪").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:195)
                TextField("检索题名、作者角色、刊物或编号",text:$query)
                Text("\(found.count) 项").foregroundStyle(.secondary)
            }
            if found.isEmpty {
                ContentUnavailableView("没有匹配的成果",systemImage:"books.vertical",description:Text("可从右上角登记成果，关联已有书稿或科研项目。"))
            } else {rows(found)}
        }
    }
    private var reportView:some View {
        let report=OutputReport(store.data,year:mode==3 ? academicYear:year,plan:mode==1 ? plan:nil,minutes:unit,schoolYear:mode==3)
        return VStack(alignment:.leading,spacing:14){
            HStack{
                if mode==1 {
                    Picker("聘期",selection:Binding(get:{plan?.id},set:{selection=$0})){
                        ForEach(plans){p in Text(p.name+" · "+dayTitle(p.first)).tag(Optional(p.id))}
                    }.frame(maxWidth:320)
                    Button("编辑聘期"){editing=plan}
                } else if mode==3 {
                    Stepper(String(academicYear)+"–"+String(academicYear+1)+" 学年",value:$academicYear,in:1000...9998).fixedSize()
                    Button("本学年"){academicYear=TeachingLoad.schoolYear(Date())}
                } else {
                    Stepper("\(String(year)) 年",value:$year,in:1000...9999).fixedSize()
                    Button("今年"){year=Civil.cal.component(.year,from:Date())}
                }
                Spacer()
                Button("导出 Word"){export(report,"docx")}.disabled(report.entries.isEmpty && report.load.total.sessions==0)
                Button("成果明细 Excel"){export(report,"xlsx")}.disabled(report.entries.isEmpty)
            }
            VStack(alignment:.leading,spacing:16){
                Text(report.title).font(.folio(21))
                HStack(spacing:18){
                    ForEach(OutputType.allCases,id:\.self){k in
                        let n=report.count(k)
                        let goal=report.targets[k.rawValue] ?? 0
                        VStack(alignment:.leading,spacing:5){
                            Text(k.rawValue).font(.callout)
                            Text(goal>0 ? "\(n) / \(goal)":"\(n) 项").font(.folio(22))
                            if goal>0 {
                                ProgressView(value:Double(min(n,goal)),total:Double(goal)).tint(palette.tint)
                                Text(String(n*100/goal)+"% · "+(n>=goal ? "已达标":"还差 \(goal-n) 项")).font(.caption)
                            } else if mode==1 {Text("未设目标").font(.caption)}
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.padding(20).foregroundStyle(.primary).frame(maxWidth:.infinity,alignment:.leading)
                .background(ThemeWash(palette:palette)).clipShape(RoundedRectangle(cornerRadius:12))
            if report.load.total.sessions>0 {
                Label(report.load.total.line(report.load.unit)+" · 每学时 "+String(report.load.unit)+" 分钟",systemImage:"graduationcap")
            }
            if let status=report.teachingStatus {Text(status).font(.headline).foregroundStyle(palette.tint)}
            Text("其中　"+report.details.joined(separator:"　")).font(.callout)
            Text("共 \(report.entries.count) 项 · 按成果日期统计已勾选的记录，含起止两日。导出不含内部备注。").foregroundStyle(.secondary)
            if report.entries.isEmpty {
                ContentUnavailableView("本期暂无计入的成果",systemImage:"doc.text",description:Text("在档案中打开一条记录，确认日期并勾选「计入聘期、自然年和学年统计」。"))
            } else {rows(report.entries)}
        }
    }
    private func rows(_ entries:[OutputRecord])->some View {
        ScrollView {
            LazyVStack(spacing:10){
                ForEach(entries){r in
                    Button{record=r}label:{
                        HStack(spacing:18){
                            VStack(spacing:6){
                                Text(r.kind.rawValue).font(.folio(16)).foregroundStyle(palette.tint)
                                Text(dayTitle(r.day)).font(.caption.monospacedDigit())
                            }.frame(width:92)
                            Divider()
                            VStack(alignment:.leading,spacing:6){
                                Text(r.title).font(.folio(18)).lineLimit(2)
                                Text(r.detail).foregroundStyle(.secondary).lineLimit(1)
                                if let progress=r.progress(store.data){Text(progress).font(.caption).lineLimit(2)}
                            }
                            Spacer()
                            VStack(spacing:6){
                                Text(r.stage).padding(.horizontal,10).padding(.vertical,4).background(palette.tint.opacity(0.11),in:Capsule())
                                Text(r.credited ? "已计入":"仅跟踪").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName:"chevron.right").foregroundStyle(.secondary)
                        }.deskCard().contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(2)
        }
    }
    private func export(_ report:OutputReport,_ ext:String){
        let panel=NSSavePanel()
        if let type=UTType(filenameExtension:ext){panel.allowedContentTypes=[type]}
        panel.nameFieldStringValue="KongDo-"+report.title.replacingOccurrences(of:"/",with:"-")+"."+ext
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let data=try ext=="xlsx" ? Exchange.workbook(report.rows):JournalFile.make(report.document,"docx")
            try data.write(to:url,options:.atomic)
        } catch {store.message=error.localizedDescription}
    }
}

private func outputDate(_ key:Binding<Int>)->Binding<Date>{
    Binding(get:{Recess.date(key.wrappedValue) ?? Date()},set:{key.wrappedValue=Habit.key($0)})
}

struct OutputEditor:View {
    @ObservedObject var store:Store
    @State var value:OutputRecord
    @State private var duplicate=false
    @State private var deleting=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            StudyHeading(value.kind.rawValue+"档案","ACADEMIC RECORD")
            Form {
                TextField("名称",text:$value.title,axis:.vertical).lineLimit(1...3)
                Picker("类型",selection:$value.subtype){ForEach(value.kind.types,id:\.self){Text($0).tag($0)}}
                Picker("阶段",selection:$value.stage){ForEach(value.kind.stages,id:\.self){Text($0).tag($0)}}
                DatePicker("成果日期",selection:outputDate($value.day),displayedComponents:.date)
                Toggle("计入聘期、自然年和学年统计",isOn:$value.credited)
                if store.data.hasSimilar(value){
                    Label("可能已有同名成果或相同编号，保存前请核对。",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                }
                TextField("本人角色或署名顺序",text:$value.role)
                TextField(value.kind.source,text:$value.source)
                TextField("DOI、ISBN、编号或链接",text:$value.reference)
                linkPicker
                TextField("内部备注（不导出）",text:$value.note,axis:.vertical).lineLimit(2...6)
                Text(value.kind == .book ? "可在备注中记录合同、修订与校样安排。":"内部备注可通过本机全局搜索查找。").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped)
            HStack{
                if store.data.records.contains(where:{$0.id==value.id}){
                    Button("删除",role:.destructive){deleting=true}
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    if store.data.hasSimilar(value){duplicate=true}else{saveRecord()}
                }.keyboardShortcut(.defaultAction).disabled(!value.valid)
            }
        }.padding(22).frame(width:610,height:620)
        .alert("发现可能重复的成果",isPresented:$duplicate){
            Button("取消",role:.cancel){}
            Button("仍然保存"){saveRecord()}
        } message:{Text("存在相同编号、链接或同类型同名成果，请核对后再决定是否分别登记。")}
        .alert("删除这条成果档案？",isPresented:$deleting){
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){
                var a=store.data;a.registry.entries.removeAll{$0.id==value.id}
                if store.commit(a){dismiss()}
            }
        } message:{Text("关联的书稿和科研项目将保留。")}
    }
    private func saveRecord(){
        var db=store.data;db.put(value)
        if store.commit(db){dismiss()}
    }
    private var linkPicker:some View {
        let books:[(UUID,String)]=value.kind == .book ? store.data.school.books.map{($0.id,"书稿 · "+$0.name)}:[]
        let choices=books+store.data.orderedProjects.map{($0.id,"项目 · "+$0.name)}
        return VStack(alignment:.leading){
            Picker(value.kind == .book ? "关联书稿或项目":"关联项目",selection:$value.link){
                Text("不关联").tag(nil as UUID?)
                if let id=value.link,!choices.contains(where:{$0.0==id}) {Text("原关联失效").tag(Optional(id))}
                ForEach(choices,id:\.0){pair in Text(pair.1).tag(Optional(pair.0))}
            }.onChange(of:value.link){
                if value.title.isEmpty,let pair=choices.first(where:{$0.0==value.link}){value.title=String(pair.1.dropFirst(5))}
            }
            if let p=value.progress(store.data){Text(p).font(.caption).foregroundStyle(.secondary)}
        }
    }
}

private struct PlanEditor:View {
    @ObservedObject var store:Store
    @State var value:AppointmentPlan
    let choose:(UUID?)->Void
    @State private var deleting=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            StudyHeading("聘期考核","REVIEW PERIOD")
            Form {
                TextField("聘期名称",text:$value.name)
                DatePicker("起始日期",selection:outputDate($value.first),displayedComponents:.date)
                DatePicker("结束日期",selection:outputDate($value.last),displayedComponents:.date)
                Button("从起始日计算三年聘期"){value.threeYears()}.disabled(value.first>99961231)
                Text("统计包含起止两日。目标按个人填写值计算，未设目标时仅统计数量。").font(.caption).foregroundStyle(.secondary)
                if value.last<value.first {Text("结束日期早于起始日期").foregroundStyle(.red)}
                Section("已授教学目标"){
                    TextField("目标学时（0 表示不设目标）",value:Binding(get:{value.teachingTarget ?? 0},set:{value.teachingTarget=$0==0 ? nil:$0}),format:.number.grouping(.never))
                    Text("只计已标记授课的课次，学时长度沿用教学工作量设置。").font(.caption)
                }
                Section("分类目标（0 表示只统计数量）"){
                    ForEach(OutputType.allCases,id:\.self){kind in
                        let goal=Binding<Int>(get:{value.targets[kind.rawValue] ?? 0},set:{value.targets[kind.rawValue]=$0})
                        Stepper("\(kind.rawValue) · \(goal.wrappedValue) 项",value:goal,in:0...9999)
                    }
                }
                Section("成果分项（包含在分类总数中）"){
                    ForEach(OutputDetail.allCases,id:\.self){kind in
                        let goal=Binding<Int>(get:{value.targets[kind.rawValue] ?? 0},set:{value.targets[kind.rawValue]=$0})
                        Stepper("\(kind.rawValue) · \(goal.wrappedValue) 项",value:goal,in:0...9999)
                    }
                }
            }.formStyle(.grouped)
            HStack{
                if store.data.registry.plans.contains(where:{$0.id==value.id}){
                    Button("删除聘期",role:.destructive){deleting=true}
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save(false)}.keyboardShortcut(.defaultAction).disabled(!value.valid)
            }
        }.padding(22).frame(width:490,height:510)
        .alert("删除聘期设置并保留全部成果？",isPresented:$deleting){
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){save(true)}
        }
    }
    private func save(_ remove:Bool){
        var a=store.data
        a.registry.plans.removeAll{$0.id==value.id}
        if !remove {a.registry.plans.append(value)}
        if store.commit(a){choose(remove ? nil:value.id);dismiss()}
    }
}
