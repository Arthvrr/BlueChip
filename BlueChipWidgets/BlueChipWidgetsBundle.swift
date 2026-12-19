//
//  BlueChipWidgetsBundle.swift
//  BlueChipWidgets
//

import WidgetKit
import SwiftUI

@main
struct BlueChipWidgetsBundle: WidgetBundle {
    var body: some Widget {
        // Widgets du bureau / Centre de notifications
        TodaysMovesWidget()
        PerformanceYTDWidget()
        DividendsMonthWidget()
        NextEventsWidget()
        TotalPortfolioWidget()
        CompositionWidget()
        WatchlistWidget()
        MonthlyDividendsWidget()
        GoalsWidget()
        // Boutons du Centre de contrôle (regroupés : un bundle accepte au plus 10 éléments)
        BlueChipControlsBundle().body
    }
}

struct BlueChipControlsBundle: WidgetBundle {
    var body: some Widget {
        PrivacyModeControl()
        RefreshPricesControl()
        AddTransactionControl()
        AddPositionControl()
        AddTodoControl()
    }
}
