import SwiftUI
import TipKit

struct PhraseTip: Tip {
    var title: Text { Text("一次收下整個片語") }
    var message: Text? { Text("先點第一個詞，再點最後一個詞。") }
    var image: Image? { Image(systemName: "text.word.spacing") }
}

struct MissedCardsTip: Tip {
    static let missedRound = Event(id: "endedRoundWithMisses")
    var title: Text { Text("下次從錯題接著練") }
    var message: Text? { Text("點「只考錯題」，只練還沒答對的詞。") }
    var image: Image? { Image(systemName: "arrow.clockwise.circle") }
    var rules: [Rule] {
        #Rule(Self.missedRound) { $0.donations.count > 0 }
    }
}
