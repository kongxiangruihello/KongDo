import SwiftUI

struct FocusReview:View {
    @ObservedObject var store:Store
    @State private var year=Civil.cal.component(.year,from:Date())
    @State private var day:Date?
    @State private var removal:UUID?
    private var c:Calendar {Civil.cal}
    private var start:Date {c.date(from:DateComponents(year:year,month:1,day:1))!}
    private func total(_ daily:[Date:Double],since date:Date)->Int {
        Int(daily.filter{$0.key>=date && $0.key<=Date()}.values.reduce(0,+))
    }
    var body:some View {
        let history=store.book.history
        let daily=store.book.daily()
        let today=c.startOfDay(for:Date())
        let list=history.filter{run in
            guard let day else{return true}
            let end=Civil.plus(day,1)
            return run.pieces.contains{$0.start<end && $0.end>day}
        }
        return VStack(alignment:.leading,spacing:16){
            HStack(spacing:14){
                metric("今天",total(daily,since:today))
                metric("本周",total(daily,since:Civil.week(today)))
                metric("本月",total(daily,since:c.dateInterval(of:.month,for:today)!.start))
            }
            HStack {
                Text("\(String(year)) 年专注热力图").font(.title3.bold())
                Button{year-=1;day=nil}label:{Image(systemName:"chevron.left")}.disabled(year<=1900)
                Button{year+=1;day=nil}label:{Image(systemName:"chevron.right")}.disabled(year>=c.component(.year,from:today))
                Spacer()
                Text("少").font(.caption)
                ForEach([0,1,30,60,120],id:\.self){n in
                    RoundedRectangle(cornerRadius:3).fill(tone(Double(n)*60)).frame(width:12,height:12)
                }
                Text("多").font(.caption)
            }
            heatmap(daily)
            HStack{
                Text(day?.formatted(date:.abbreviated,time:.omitted) ?? "全部专注记录").font(.headline)
                if let day {
                    Text(clockText(Int(daily[day] ?? 0))).monospacedDigit()
                    Button("显示全部"){self.day=nil}
                }
                Spacer()
                Text("仅统计已结束的专注 · 历史行显示整次时长").font(.caption).foregroundStyle(.secondary)
            }
            if list.isEmpty {ContentUnavailableView("暂无记录",systemImage:"hourglass")}
            else {
                List(list){entry in
                    HStack(spacing:14){
                        Image(systemName:entry.kind == .tomato ? "timer":"clock").foregroundStyle(.teal)
                        VStack(alignment:.leading,spacing:4){
                            Text(entry.title).font(.headline).lineLimit(1)
                            Text((entry.pieces.first?.start.formatted() ?? "")+" · "+entry.kind.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(clockText(Int(entry.seconds))).monospacedDigit()
                        Button{removal=entry.id}label:{Image(systemName:"trash")}.buttonStyle(.plain)
                    }.padding(.vertical,5)
                }.listStyle(.inset)
            }
        }.padding(20)
        .alert("删除这条专注记录？",isPresented:Binding(get:{removal != nil},set:{if !$0 {removal=nil}})){
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){if let id=removal {store.data.focus?.history.removeAll{$0.id==id}}}
        }
    }
    private func metric(_ label:String,_ seconds:Int)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(label).foregroundStyle(.secondary)
            Text(clockText(seconds)).font(.system(size:26,weight:.semibold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading).padding(15).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:13))
    }
    private func tone(_ seconds:Double)->Color {
        seconds<=0 ? Color.secondary.opacity(0.10):Color.teal.opacity(seconds<1800 ? 0.27:seconds<3600 ? 0.5:seconds<7200 ? 0.75:1)
    }
    private func heatmap(_ daily:[Date:Double])->some View {
        let first=Civil.week(start)
        let end=c.date(byAdding:.year,value:1,to:start)!
        let count=((c.dateComponents([.day],from:first,to:end).day ?? 365)+6)/7
        return HStack(spacing:2){
            VStack(spacing:2){
                ForEach(["一","二","三","四","五","六","日"],id:\.self){s in Text(s).font(.system(size:9)).frame(height:13)}
            }
            ForEach(0..<count,id:\.self){w in
                VStack(spacing:2){
                    ForEach(0..<7,id:\.self){n in
                        let date=Civil.plus(first,w*7+n)
                        let seconds=daily[date] ?? 0
                        let valid=date>=start && date<end
                        RoundedRectangle(cornerRadius:2).fill(valid ? tone(seconds):Color.clear)
                            .frame(height:13)
                            .overlay{if date==day {RoundedRectangle(cornerRadius:2).stroke(Color.primary)}}
                            .onTapGesture{if valid {day=date}}
                            .help(date.formatted(date:.abbreviated,time:.omitted)+" · "+clockText(Int(seconds)))
                    }
                }
            }
        }.frame(height:103)
    }
}
