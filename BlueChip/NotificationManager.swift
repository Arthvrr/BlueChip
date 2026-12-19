import Foundation
import UserNotifications
import Combine
import AppKit

class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    
    static let shared = NotificationManager()

    /// Notification interne : demande d'ouvrir une page (userInfo["tab"] = AppTab.rawValue)
    static let openTabNotification = NSNotification.Name("BlueChipOpenTabFromNotification")
    /// Page demandée par un clic sur une notification alors que la fenêtre n'était pas encore prête
    var pendingTab: AppTab? = nil
    
    override private init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }
    
    func requestAuthorization() {
        let options: UNAuthorizationOptions = [.alert, .sound, .badge]
        UNUserNotificationCenter.current().requestAuthorization(options: options) { _, _ in }
    }

    /// Choisit le texte selon l'option "Hide amounts in notifications"
    private func resolvedBody(_ body: String, _ redactedBody: String?) -> String {
        if NotificationPrefs.hideAmounts, let redactedBody { return redactedBody }
        return body
    }
    
    // 1. Notification immédiate
    func sendImmediateNotification(kind: NotificationKind, title: String, subtitle: String = "", body: String,
                                   redactedBody: String? = nil, identifier: String = UUID().uuidString) {
        guard NotificationPrefs.isEnabled(kind) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = resolvedBody(body, redactedBody)
        content.sound = .default
        content.userInfo = ["tab": kind.tab.rawValue]
        
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    // 2. Notification programmée pour le Calendrier des Événements
    func scheduleCalendarNotification(for date: Date, title: String, body: String, redactedBody: String? = nil, identifier: String) {
        guard NotificationPrefs.isEnabled(.calendarEvents) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = resolvedBody(body, redactedBody)
        content.sound = .default
        content.userInfo = ["tab": NotificationKind.calendarEvents.tab.rawValue]
        
        let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
    
    func cancelScheduledNotification(identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // Clic sur une notification : on ouvre l'app sur la bonne page
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let raw = response.notification.request.content.userInfo["tab"] as? String
        DispatchQueue.main.async {
            if let raw, let tab = AppTab(rawValue: raw) {
                self.pendingTab = tab
                NotificationCenter.default.post(name: Self.openTabNotification, object: nil, userInfo: ["tab": raw])
            }
            NotificationCenter.default.post(name: MenuBarController.openMainAppNotification, object: nil)
        }
        completionHandler()
    }
}
