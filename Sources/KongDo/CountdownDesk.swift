import SwiftUI

struct AnniversaryDesk:View {
    @ObservedObject var store:Store
    var body:some View {
        TimelineView(.everyMinute){tick in
            VStack(spacing:16){
                if let pin=store.data.pinned {
                    HStack{
                        Label(pin.name,systemImage:"pin.fill").font(.folio(24)).lineLimit(2)
                        Spacer()
                        Text(pin.distance(tick.date)).font(.folio(32)).foregroundStyle(Color.accentColor)
                    }.padding(22).studySurface()
                }
                DayManager(store:store,close:{},embedded:true,now:tick.date).studySurface()
            }.frame(maxWidth:900).padding(24)
        }
    }
}
