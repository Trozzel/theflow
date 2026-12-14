import Foundation
import UserNotifications
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

final class ReminderBridge: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ReminderBridge()
  private let center = UNUserNotificationCenter.current()
  private let key = "theflow.reminders"
  private let prefix = "theflow.reminder."

  func register(messenger: FlutterBinaryMessenger) {
    center.delegate = self
    let channel = FlutterMethodChannel(name: "theflow/reminders", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      Task { @MainActor in
        do {
          switch call.method {
          case "settings":
            var values = UserDefaults.standard.dictionary(forKey: key) ?? [:]
            values["denied"] = await center.notificationSettings().authorizationStatus == .denied
            result(values)
          case "save":
            guard let values = call.arguments as? [String: Any] else {
              result(FlutterError(code: "settings", message: "Invalid reminder settings", details: nil))
              return
            }
            let enabled = values["due"] as? Bool == true || values["deferred"] as? Bool == true ||
              (values["minutes"] as? Int ?? 0) > 0
            if enabled {
              guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                result(false)
                return
              }
            }
            UserDefaults.standard.set(values, forKey: key)
            result(true)
          case "replace":
            guard let alerts = call.arguments as? [[String: Any]] else {
              result(FlutterError(code: "schedule", message: "Invalid reminders", details: nil))
              return
            }
            try await replace(alerts)
            result(nil)
          default:
            result(FlutterMethodNotImplemented)
          }
        } catch {
          result(FlutterError(code: "notifications", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func replace(_ alerts: [[String: Any]]) async throws {
    let pending = await center.pendingNotificationRequests()
    let existing = Dictionary(uniqueKeysWithValues: pending.filter {
      $0.identifier.hasPrefix(prefix)
    }.map { ($0.identifier, $0) })
    let sound = UserDefaults.standard.dictionary(forKey: key)?["sound"] as? Bool ?? true
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    var desired = [String: UNNotificationRequest]()
    for alert in alerts {
      guard let id = alert["id"] as? String, let name = alert["name"] as? String,
            let label = alert["label"] as? String, let seconds = alert["fire"] as? Int else { continue }
      let date = Date(timeIntervalSince1970: TimeInterval(seconds))
      guard date > Date() else { continue }
      let components = calendar.dateComponents(
        [.timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
      let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
      let content = UNMutableNotificationContent()
      content.title = label
      content.body = name
      content.sound = sound ? .default : nil
      let identifier = prefix + id
      desired[identifier] = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
    let stale = existing.keys.filter { desired[$0] == nil }
    if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
    for (id, request) in desired {
      if let old = existing[id], old.content.title == request.content.title,
         old.content.body == request.content.body, (old.content.sound != nil) == sound,
         (old.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() == (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() { continue }
      try await center.add(request)
    }
  }

  func userNotificationCenter(_ center: UNUserNotificationCenter,
                              willPresent notification: UNNotification,
                              withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
    completionHandler([.banner, .list, .sound])
  }
}
