//
//  BlueChipControls.swift
//  BlueChipWidgets
//
//  Boutons du Centre de contrôle (et de la barre des menus) :
//  Privacy Mode, Refresh Prices, Add Transaction, Add To Do, Add Position.
//  Intents : BlueChipControlIntents.swift (copie identique dans l'app).
//

import WidgetKit
import SwiftUI
import AppIntents

struct PrivacyValueProvider: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool { BlueChipShared.privacyOn }
}

struct PrivacyModeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: BlueChipShared.privacyControlKind, provider: PrivacyValueProvider()) { isOn in
            ControlWidgetToggle("BlueChip Privacy", isOn: isOn, action: SetBlueChipPrivacyIntent()) { on in
                Label(on ? "Numbers hidden" : "Numbers visible", systemImage: on ? "eye.slash.fill" : "eye.fill")
            }
        }
        .displayName("BlueChip Privacy Mode")
        .description("Hide or show every number in BlueChip and its widgets.")
    }
}

struct RefreshPricesControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "BlueChipRefreshControl") {
            ControlWidgetButton(action: RefreshBlueChipIntent()) {
                Label("Refresh Prices", systemImage: "arrow.clockwise")
            }
        }
        .displayName("Refresh BlueChip Prices")
        .description("Reload live prices in BlueChip and its widgets.")
    }
}

struct AddTransactionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "BlueChipAddTransactionControl") {
            ControlWidgetButton(action: OpenBlueChipActionIntent(action: .addTransaction)) {
                Label("Add Transaction", systemImage: "arrow.left.arrow.right")
            }
        }
        .displayName("BlueChip: Add Transaction")
        .description("Open BlueChip on a new transaction.")
    }
}

struct AddTodoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "BlueChipAddTodoControl") {
            ControlWidgetButton(action: OpenBlueChipActionIntent(action: .addTodo)) {
                Label("Add To Do", systemImage: "checklist")
            }
        }
        .displayName("BlueChip: Add To Do")
        .description("Open BlueChip on a new To Do.")
    }
}

struct AddPositionControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "BlueChipAddPositionControl") {
            ControlWidgetButton(action: OpenBlueChipActionIntent(action: .addPosition)) {
                Label("Add Position", systemImage: "plus.circle")
            }
        }
        .displayName("BlueChip: Add Position")
        .description("Open BlueChip on a new position.")
    }
}
