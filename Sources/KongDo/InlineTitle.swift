import SwiftUI

enum TitleTarget:Hashable {
    case task(UUID),project(UUID),phase(UUID,UUID)
}
extension Archive {
    mutating func renameTitle(_ target:TitleTarget,from original:String,to draft:String)->Bool {
        let name=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else{return false}
        switch target {
        case .task(let id):
            guard let i=items.firstIndex(where:{$0.id==id && !$0.trashed}),items[i].title==original else{return false}
            items[i].title=name
        case .project(let id):
            guard var g=objectives.first(where:{$0.id==id && !$0.archived}),g.name==original else{return false}
            g.name=name;updateGoal(g)
        case .phase(let id,let phase):
            guard var g=objectives.first(where:{$0.id==id && !$0.archived}),
                  let i=g.phases.firstIndex(where:{$0.id==phase}),g.phases[i].title==original else{return false}
            g.phases[i].title=name;updateGoal(g)
        }
        return true
    }
}

struct InlineTitle<Label:View>:View {
    let store:Store
    let target:TitleTarget
    let value:String
    let enabled:Bool
    @Binding var editing:TitleTarget?
    @ViewBuilder let label:()->Label
    @FocusState private var focused:Bool
    @State private var hovering=false
    @State private var text=""
    @State private var original=""
    var body:some View {
        HStack(spacing:5){
            if editing==target && enabled {
                TextField("名称",text:$text).textFieldStyle(.roundedBorder)
                    .focused($focused).onSubmit{save()}.onExitCommand{editing=nil}
                    .onAppear{original=value;text=value;focused=true}
                Button(action:save){Image(systemName:"checkmark.circle.fill")}.help("保存")
                    .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button{editing=nil}label:{Image(systemName:"xmark.circle")}.help("取消")
            } else {
                label()
                if enabled {
                    Button{editing=target}label:{Image(systemName:"pencil").frame(width:18,height:20)}
                        .help("行内改名").accessibilityLabel("行内改名").opacity(hovering ? 1:0.38)
                }
            }
        }.buttonStyle(.plain).onHover{hovering=$0}
    }
    private func save(){
        guard editing==target,!text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        var db=store.data
        guard db.renameTitle(target,from:original,to:text) else{store.feedback("内容已变化，请取消后重新编辑");return}
        if db==store.data || store.commit(db){editing=nil}
    }
}
