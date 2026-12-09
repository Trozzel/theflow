#if os(iOS)
import Foundation
import WatchConnectivity

private struct WatchItem:Codable {let id:String;let name:String}
private struct Ack:Decodable {}
final class PhoneBridge:NSObject,WCSessionDelegate {
    static let shared = PhoneBridge()
    private var store:Store?
    func start(_ store:Store) {
        self.store = store
        if WCSession.isSupported() {WCSession.default.delegate = self;WCSession.default.activate()}
    }
    func refresh() async {
        let session = WCSession.default
        guard let store, session.activationState == .activated, session.isWatchAppInstalled else {return}
        do {
            let items = try await store.call(["operation":"watch_inbox"],as:[WatchItem].self)
            try session.updateApplicationContext(["items":try JSONEncoder().encode(items)])
        } catch {NSLog("Watch refresh failed: %@",error.localizedDescription)}
    }
    func session(_ session:WCSession,didReceiveUserInfo info:[String:Any]) {
        guard let id = info["id"] as? String, let store else {return}
        let edit:[String:String]
        if let name = info["name"] as? String {edit = ["kind":"capture","name":name]}
        else if let task = info["task"] as? String, let at = info["at"] as? String {edit = ["kind":"complete","task":task,"at":at]}
        else {return}
        Task {
            do {
                _ = try await store.call(["operation":"watch_edit","id":id,"edit":edit],as:Ack.self)
                await MainActor.run {NotificationCenter.default.post(name:Notification.Name("TheFlowWatchEdit"),object:nil)}
                session.transferUserInfo(["ack":id])
                await refresh()
            } catch {NSLog("Watch edit failed: %@",error.localizedDescription)}
        }
    }
    func session(_ session:WCSession,activationDidCompleteWith activationState:WCSessionActivationState,error:Error?) {Task {await refresh()}}
    func sessionDidBecomeInactive(_ session:WCSession) {}
    func sessionDidDeactivate(_ session:WCSession) {session.activate()}
}
#endif
