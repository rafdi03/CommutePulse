import SwiftUI
import WidgetKit

@main
struct CommutePulseWidgetBundle: WidgetBundle {
    var body: some Widget {
        Widget1_ScheduleWidget()
        Widget2_MapRecommendWidget()
        Widget3_CombinedWidget()
    }
}
