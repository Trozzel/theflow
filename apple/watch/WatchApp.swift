import SwiftUI
import WatchConnectivity

private struct Item: Codable, Identifiable {let id: UUID; let name: String}
private struct Edit: Codable {
    let id: UUID
    let name: String?
    let task: UUID?
    let at: Date
}
private struct Cache: Codable {
    var items = [Item]()
    var pending = [Edit]()
}
private final class WatchStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var cache = Cache()
    @Published var draft = ""
    @Published var problem: String?
    private let file = URL.documentsDirectory.appendingPathComponent("watch-inbox.json")
    override init() {
        super.init()
        do { if FileManager.default.fileExists(atPath:file.path) { cache = try JSONDecoder().decode(Cache.self,from:Data(contentsOf:file)) } }
        catch {problem = error.localizedDescription}
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func enqueue(name:String? = nil, task:UUID? = nil) {
        var updated = cache
        updated.pending.append(Edit(id: UUID(), name:name, task:task, at:Date()))
        if save(updated) {
            if name != nil { draft = "" }
            flush()
        }
    }
    @discardableResult private func save(_ next:Cache) -> Bool {
        do {try JSONEncoder().encode(next).write(to:file,options:.atomic); cache = next; return true}
        catch {problem = error.localizedDescription; return false}
    }
    func flush() {
        let session = WCSession.default
        guard session.activationState == .activated else {return}
        let queued = Set(session.outstandingUserInfoTransfers.compactMap {$0.userInfo["id"] as? String})
        for edit in cache.pending where !queued.contains(edit.id.uuidString) {
            var message:[String:Any] = ["id":edit.id.uuidString,"at":ISO8601DateFormatter().string(from:edit.at)]
            message["name"] = edit.name
            message["task"] = edit.task?.uuidString
            session.transferUserInfo(message)
        }
    }
    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {self.flush()}
    }
    func session(_ session: WCSession,didReceiveUserInfo info:[String:Any]) {
        guard let id = info["ack"] as? String else {return}
        DispatchQueue.main.async {
            var updated = self.cache
            updated.pending.removeAll {$0.id.uuidString == id}
            self.save(updated)
        }
    }
    func session(_ session:WCSession,didReceiveApplicationContext context:[String:Any]) {
        guard let data = context["items"] as? Data, let items = try? JSONDecoder().decode([Item].self,from:data) else {return}
        DispatchQueue.main.async {var updated = self.cache; updated.items = items; self.save(updated); self.flush()}
    }
}
private struct WatchInbox: View {
    @ObservedObject var store:WatchStore
    
    var body: some View {
        List {
            TextField("Inbox task",text:$store.draft)
                .textInputAutocapitalization(.sentences)
            Button("Add to Inbox") {
                store.enqueue(name: store.draft.trimmingCharacters(in: .whitespacesAndNewlines))
            }.disabled(store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ForEach(store.cache.items.filter { item in !store.cache.pending.contains {$0.task == item.id} }) { item in
                Button(item.name) {store.enqueue(task:item.id)}
            }
            if !store.cache.pending.isEmpty {Text("\(store.cache.pending.count) awaiting phone")}
            if let problem = store.problem {Text(problem)}
        }.onAppear {store.flush()}
    }
}
@main private struct WatchApp: App {
    @StateObject private var store = WatchStore()
    var body: some Scene { WindowGroup { WatchInbox(store:store) } }
}
