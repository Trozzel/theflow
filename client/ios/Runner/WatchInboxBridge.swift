import Flutter
import Foundation
import WatchConnectivity

final class WatchInboxBridge: NSObject, WCSessionDelegate {
  private struct Capture: Codable {
    let id: String
    let name: String
  }

  private var channel: FlutterMethodChannel?

  func start() {
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "theflow/watch_inbox", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      do {
        switch call.method {
        case "pending":
          result(try self.pending().map { ["id": $0.id, "name": $0.name] })
        case "acknowledge":
          guard let id = call.arguments as? String else {
            return result(FlutterError(code: "watch_capture", message: "Missing capture ID.", details: nil))
          }
          try self.save(self.pending().filter { $0.id != id })
          self.acknowledge(id, session: .default)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "watch_capture", message: error.localizedDescription, details: nil))
      }
    }
  }

  private func queueFile() throws -> URL {
    try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent("watch-captures.json")
  }

  private func pending() throws -> [Capture] {
    do {
      return try JSONDecoder().decode([Capture].self, from: Data(contentsOf: queueFile()))
    } catch CocoaError.fileReadNoSuchFile {
      return []
    }
  }

  private func save(_ captures: [Capture]) throws {
    try JSONEncoder().encode(captures).write(to: queueFile(), options: .atomic)
  }

  private func acknowledge(_ id: String, session: WCSession) {
    guard session.activationState == .activated else { return }
    session.transferUserInfo(["ack": id])
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
    guard let id = userInfo["id"] as? String, UUID(uuidString: id) != nil,
          let name = userInfo["name"] as? String, !name.isEmpty else { return }
    DispatchQueue.main.async {
      do {
        let captures = try self.pending()
        if !captures.contains(where: { $0.id == id }) {
          try self.save(captures + [Capture(id: id, name: name)])
        }
        self.channel?.invokeMethod("received", arguments: nil)
      } catch {
        NSLog("Could not queue TheFlow Watch capture: %@", error.localizedDescription)
      }
    }
  }

  func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
    error: Error?
  ) {}

  func sessionDidBecomeInactive(_ session: WCSession) {}

  func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }
}
