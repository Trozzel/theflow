import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDropInteractionDelegate {
  private var noteDropChannel: FlutterMethodChannel?
  private var noteDropArea: (id: Int, bounds: CGRect)?
  private let watchInbox = WatchInboxBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    watchInbox.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    SyncKeychain.register(messenger: engineBridge.applicationRegistrar.messenger())
    ReminderBridge.shared.register(messenger: engineBridge.applicationRegistrar.messenger())
    DocumentBridge.shared.register(messenger: engineBridge.applicationRegistrar.messenger())
    watchInbox.register(messenger: engineBridge.applicationRegistrar.messenger())

    let timeZoneChannel = FlutterMethodChannel(
      name: "theflow/device_timezone",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    timeZoneChannel.setMethodCallHandler { call, result in
      if call.method == "current" {
        result(TimeZone.autoupdatingCurrent.identifier)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    let linksChannel = FlutterMethodChannel(
      name: "theflow/web_links",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    linksChannel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let value = call.arguments as? String, let url = Self.noteLink(value) else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in
        result(opened)
      }
    }
    let dropsChannel = FlutterMethodChannel(
      name: "theflow/note_drops",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    noteDropChannel = dropsChannel
    dropsChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "setDropArea",
            let values = call.arguments as? [String: Any],
            let id = values["id"] as? Int else {
        result(FlutterMethodNotImplemented)
        return
      }
      if let bounds = values["bounds"] as? [Double], bounds.count == 4,
         bounds.allSatisfy(\.isFinite), bounds[2] > 0, bounds[3] > 0 {
        self.noteDropArea = (
          id, CGRect(x: bounds[0], y: bounds[1], width: bounds[2], height: bounds[3])
        )
      } else if self.noteDropArea?.id == id {
        self.noteDropArea = nil
      }
      result(nil)
    }
  }

  private static func messageLink(_ value: String) -> URL? {
    guard value.lowercased().hasPrefix("message:") else { return nil }
    let suffix = value.dropFirst("message:".count)
    let encoded = suffix.hasPrefix("//") ? suffix.dropFirst(2) : suffix
    guard let id = String(encoded).removingPercentEncoding,
          id.range(of: #"^<[^<>\s@]+@[^<>\s@]+>$"#, options: .regularExpression) != nil,
          id.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    guard let address = id.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
    return URL(string: "message://\(address)")
  }

  private static func noteLink(_ value: String) -> URL? {
    if let link = messageLink(value) { return link }
    guard let url = URL(string: value),
          let scheme = url.scheme?.lowercased(),
          let host = url.host, !host.isEmpty else { return nil }
    if scheme == "obsidian" {
      return host.lowercased() == "open" && url.path.isEmpty &&
        url.user == nil && url.password == nil && url.port == nil ? url : nil
    }
    return ["https", "http"].contains(scheme) ? url : nil
  }

  private func dropTarget(_ interaction: UIDropInteraction, _ session: UIDropSession) -> Int? {
    guard let area = noteDropArea, let view = interaction.view,
          area.bounds.contains(session.location(in: view)) else { return nil }
    return area.id
  }

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    noteDropArea != nil && session.canLoadObjects(ofClass: NSURL.self)
  }

  func dropInteraction(
    _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
  ) -> UIDropProposal {
    UIDropProposal(operation: dropTarget(interaction, session) == nil ? .cancel : .copy)
  }

  func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    guard let id = dropTarget(interaction, session) else { return }
    _ = session.loadObjects(ofClass: NSURL.self) { [weak self] urls in
      let links = urls.compactMap { ($0 as? URL)?.absoluteString }
        .compactMap(Self.messageLink).map(\.absoluteString)
      DispatchQueue.main.async {
        guard let self = self, self.noteDropArea?.id == id, !links.isEmpty else { return }
        self.noteDropChannel?.invokeMethod("emailDropped", arguments: ["id": id, "urls": links])
      }
    }
  }
}
