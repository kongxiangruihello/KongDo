import SwiftUI

extension Todo {
    mutating func shiftPlan(_ days:Int){
        guard days != 0 else{return}
        if let start=projectStart {projectStart=Civil.plus(start,days)}
        if let date=due {due=Civil.plus(date,days);anchor=nil;readThrough=nil}
    }
    mutating func alignPlan(from old:Todo){
        guard let a=old.finalDay,let b=finalDay,let start=old.projectStart else{return}
        let days=Civil.cal.dateComponents([.day],from:a,to:b).day ?? 0
        projectStart=Civil.plus(start,days)
    }
}
