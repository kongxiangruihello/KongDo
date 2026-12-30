import SwiftUI

struct ScheduleMonth:View {
    @Binding var month:Date
    let selected:Date
    let first:Date?
    let last:Date?
    var marks:Set<Int>?=nil
    let choose:(Date)->Void
    var body:some View {
        let c=Civil.cal
        let base=Civil.week(ReviewPeriod.month.start(month))
        let title=String(c.component(.year,from:month))+"年"+String(c.component(.month,from:month))+"月"
        return VStack(spacing:5){
            HStack(spacing:12){
                Text(title).font(.system(size:16,weight:.medium))
                Spacer()
                Button{month=ReviewPeriod.month.shift(month,-1)}label:{Image(systemName:"chevron.left").frame(width:22,height:24)}.help("上个月")
                Button{month=ReviewPeriod.month.start(Date())}label:{Image(systemName:"circle").frame(width:22,height:24)}.help("回到本月")
                Button{month=ReviewPeriod.month.shift(month,1)}label:{Image(systemName:"chevron.right").frame(width:22,height:24)}.help("下个月")
            }.buttonStyle(.plain)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:7),spacing:3){
                ForEach(Habit.labels,id:\.self){w in Text(w).font(.caption).foregroundStyle(.secondary)}
                ForEach(0..<42,id:\.self){i in cell(Civil.plus(base,i))}
            }
        }
    }
    private func cell(_ date:Date)->some View {
        let k=Habit.key(date)
        let a=first.map(Habit.key),b=last.map(Habit.key)
        let picked=marks?.contains(k) ?? (k==Habit.key(selected))
        let today=k==Habit.key(Date())
        let middle=k>=(a ?? Int.max) && k<=(b ?? Int.min)
        let label=Civil.label(date)
        let subtitle=label.components(separatedBy:" · ").last ?? label
        let tag=label.contains("休") ? "休":label.contains("班") ? "班":""
        let ink:Color=picked ? .white:today ? .blue:.primary
        return Button{choose(date)}label:{
            VStack(spacing:0){
                Text(String(k%100)).font(.system(size:13,weight:today || picked ? .semibold:.regular)).foregroundStyle(ink)
                Text(subtitle).font(.system(size:9)).foregroundStyle(picked ? Color.white:subtitle.hasSuffix("月") ? .orange:.secondary)
            }.frame(maxWidth:.infinity).frame(height:32)
            .background{
                if middle {Rectangle().fill(.blue.opacity(0.08))}
                if picked || today {Circle().fill(Color.blue.opacity(picked ? 1:0.12))}
                if !picked && (k==a || k==b) {Circle().stroke(.blue,lineWidth:1)}
            }
            .overlay(alignment:.topTrailing){
                if !tag.isEmpty {
                    Text(tag).font(.system(size:8)).foregroundStyle(tag=="休" ? Color.teal:.orange)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(k/100==Habit.key(month)/100 || picked ? 1:0.42)
        .help(dayTitle(k)+" "+label).accessibilityLabel(dayTitle(k)+" "+label)
    }
}
