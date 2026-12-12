import Cocoa
import EventKit
import FlutterMacOS

final class ForecastCalendarBridge {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "app.theflow.forecast-calendar")
  private lazy var store = EKEventStore()
  private let preferenceKey = "forecast.calendarIdentifiers"

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "theflow/forecast_calendar", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(FlutterMethodNotImplemented); return }
      self.queue.async {
        self.handle(call) { response in
          DispatchQueue.main.async { result(response) }
        }
      }
    }
  }

  private var access: String {
    let status = EKEventStore.authorizationStatus(for: .event)
    if #available(macOS 14.0, *) {
      if status == .fullAccess { return "allowed" }
      if status == .writeOnly { return "requestable" }
    } else if status == .authorized {
      return "allowed"
    }
    return status == .notDetermined ? "requestable" : "denied"
  }

  private var selected: [String] {
    UserDefaults.standard.stringArray(forKey: preferenceKey) ?? []
  }

  private func settings() -> [String: Any] {
    let permission = access
    let calendars = permission == "allowed" ? store.calendars(for: .event) : []
    return [
      "access": permission,
      "selected": selected,
      "calendars": calendars.sorted {
        $0.title.localizedStandardCompare($1.title) == .orderedAscending
      }.map { calendar in
        [
          "id": calendar.calendarIdentifier,
          "name": calendar.title,
          "account": calendar.source.title,
        ]
      },
    ]
  }

  private func connect(_ reply: @escaping FlutterResult) {
    guard access == "requestable" else { reply(settings()); return }
    let completion: EKEventStoreRequestAccessCompletionHandler = { _, error in
      self.queue.async {
        if let error = error, self.access == "requestable" {
          reply(FlutterError(code: "calendar_access", message: error.localizedDescription, details: nil))
        } else {
          reply(self.settings())
        }
      }
    }
    if #available(macOS 14.0, *) {
      store.requestFullAccessToEvents(completion: completion)
    } else {
      store.requestAccess(to: .event, completion: completion)
    }
  }

  private func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    switch call.method {
    case "settings":
      reply(settings())
    case "connect":
      connect(reply)
    case "select":
      guard let identifiers = call.arguments as? [String] else {
        reply(FlutterError(code: "invalid_calendars", message: "Choose calendars to display.", details: nil))
        return
      }
      UserDefaults.standard.set(identifiers, forKey: preferenceKey)
      reply(nil)
    case "events":
      guard let args = call.arguments as? [String: Double],
            let start = args["start"], let end = args["end"],
            start.isFinite, end.isFinite, start < end else {
        reply(FlutterError(code: "invalid_range", message: "Choose a valid calendar date range.", details: nil))
        return
      }
      reply(events(
        from: Date(timeIntervalSince1970: start / 1000),
        to: Date(timeIntervalSince1970: end / 1000)
      ))
    default:
      reply(FlutterMethodNotImplemented)
    }
  }

  private func events(from start: Date, to end: Date) -> [[String: Any]]? {
    let identifiers = Set(selected)
    guard !identifiers.isEmpty, access == "allowed" else { return nil }
    let calendars = store.calendars(for: .event).filter { identifiers.contains($0.calendarIdentifier) }
    guard !calendars.isEmpty else { return nil }
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
    return store.events(matching: predicate)
      .filter { $0.status != .canceled }
      .sorted { $0.startDate < $1.startDate }
      .map { event in
        var row: [String: Any] = [
          "title": event.title ?? "Untitled event",
          "calendar": event.calendar.title,
          "start": Int((event.startDate.timeIntervalSince1970 * 1000).rounded()),
          "end": Int((event.endDate.timeIntervalSince1970 * 1000).rounded()),
          "allDay": event.isAllDay,
        ]
        if let color = event.calendar.color?.usingColorSpace(.sRGB) {
          let red = Int((color.redComponent * 255).rounded()).clampedColorComponent
          let green = Int((color.greenComponent * 255).rounded()).clampedColorComponent
          let blue = Int((color.blueComponent * 255).rounded()).clampedColorComponent
          row["color"] = 0xff000000 | red << 16 | green << 8 | blue
        }
        return row
      }
  }
}

private extension Int {
  var clampedColorComponent: Int { Swift.max(0, Swift.min(self, 255)) }
}
