import Foundation
import TheFlowCore

func call(_ path: String, _ request: [String: Any]) throws -> [String: Any] {
    let input = try JSONSerialization.data(withJSONObject: request)
    guard let ptr = tf_request(path, String(decoding: input, as: UTF8.self)) else {
        throw NSError(domain: "Core", code: 1)
    }
    defer { tf_free(ptr) }
    let reply = try JSONSerialization.jsonObject(with: Data(String(cString: ptr).utf8)) as? [String: Any]
    guard let value = reply?["result"] as? [String: Any] else {
        throw NSError(domain: "Core", code: 2, userInfo: [NSLocalizedDescriptionKey: reply?["error"] ?? "Invalid response"])
    }
    return value
}

let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
defer { try? FileManager.default.removeItem(atPath: path) }
let created = try call(path, ["operation":"capture", "name":"Call Sam", "due":"2026-12-08T09:00:00-05:00"])
let task = try call(path, ["operation":"get_task", "id":created["id"]!])
guard let timestamp = task["due"] as? String, let date = ISO8601DateFormatter().date(from: timestamp) else { fatalError("missing date") }
let display = DateFormatter()
display.locale = Locale(identifier: "en_US_POSIX")
display.dateFormat = "HH:mm"
for (zone, expected) in [("America/New_York","09:00"), ("Europe/Berlin","15:00")] {
    display.timeZone = TimeZone(identifier: zone)!
    precondition(display.string(from: date) == expected)
    print(zone, display.string(from: date))
}
