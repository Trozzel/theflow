import Foundation
import SwiftUI
import TheFlowCore

struct InboxTask: Decodable, Identifiable {
    let id: String
    let name: String
    let due: String?
}
private struct Reply<T: Decodable>: Decodable {
    let result: T?
    let error: String?
}
struct Receipt: Decodable {}
actor Store {
    func requestData(_ request: [String:Any]) throws -> Data {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = support.appendingPathComponent("TheFlow", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: request)
        guard let ptr = tf_request(folder.appendingPathComponent("tasks.sqlite").path, String(decoding: data, as: UTF8.self)) else { throw CocoaError(.fileReadUnknown) }
        defer { tf_free(ptr) }
        return Data(String(cString: ptr).utf8)
    }
    func call<T: Decodable>(_ request: [String:Any], as type: T.Type) throws -> T {
        let reply = try JSONDecoder().decode(Reply<T>.self, from: requestData(request))
        guard let value = reply.result else { throw NSError(domain:"TheFlow",code:1,userInfo:[NSLocalizedDescriptionKey:reply.error ?? "Missing result"]) }
        return value
    }
    func inbox() throws -> [InboxTask] { try call(["operation":"inbox"],as:[InboxTask].self) }
    func capture(_ name:String,due:Date?) throws {
        var request:[String:Any]=["operation":"capture","name":name]
        if let due {request["due"]=ISO8601DateFormatter().string(from:due)}
        _ = try call(request,as:Receipt.self)
    }
    func complete(_ id: String) throws {
        _ = try call(["operation":"complete","id":id,"at":ISO8601DateFormatter().string(from: Date())],as:Receipt.self)
    }
}
private final class InboxModel: ObservableObject {
    @Published var hasDue = false
    @Published var due = Date()
    @Published var tasks: [InboxTask] = []
    @Published var name = ""
    @Published var error: String?
    @Published var conflicts = [Conflict]()
    @Published var timezone = ""
    @Published var server = UserDefaults.standard.string(forKey:"syncHost") ?? ""
    @Published var token = ""
}
private struct Inbox: View {
    let store: Store
    @StateObject private var model = InboxModel()
    var body: some View {
        NavigationStack {
            List {
                HStack {
                    TextField("New task",text:$model.name)
                    Button("Add") {
                        let text = model.name
                        Task { do { try await store.capture(text,due:model.hasDue ? model.due : nil); if model.name == text {model.name = ""}; try await refresh() } catch { model.error = error.localizedDescription } }
                    }.disabled(model.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Toggle("Due date",isOn:$model.hasDue)
                if model.hasDue {
                    DatePicker("Due",selection:$model.due)
                        .environment(\.timeZone,TimeZone(identifier:model.timezone) ?? .current)
                }
                ForEach(model.tasks) { item in
                    HStack {
                        Button { Task { do {try await store.complete(item.id); try await refresh()} catch {model.error = error.localizedDescription} } } label: {
                            Image(systemName:"circle").accessibilityLabel("Complete " + item.name)
                        }
                        VStack(alignment:.leading) {
                            Text(item.name)
                            if let value=item.due,let date=ISO8601DateFormatter().date(from:value) {
                                Text(date,format:.dateTime.month().day().hour().minute())
                                  .environment(\.timeZone,TimeZone(identifier:model.timezone) ?? .current)
                                  .font(.caption)
                            }
                        }
                    }
                }
                DisclosureGroup("Timezone") {
                    TextField("IANA timezone",text:$model.timezone)
                    Button("Use this timezone") { setZone(model.timezone) }
                    Button("Use device timezone") { setZone(TimeZone.autoupdatingCurrent.identifier) }
                }
                DisclosureGroup("Self-hosted sync") {
                    TextField("HTTPS server URL",text:$model.server)
                    SecureField("Access token",text:$model.token)
                    Button("Sync now") {
                        Task { do {
                            try await store.sync(address:model.server,token:model.token)
                            UserDefaults.standard.set(model.server,forKey:"syncHost")
                            try await refresh()
                        } catch {model.error = error.localizedDescription} }
                    }
                }
                ForEach(model.conflicts) { conflict in
                    DisclosureGroup("Review conflicting edit") {
                        Text(conflict.details).font(.caption)
                        Button("Keep synced changes") { resolve(conflict,false) }
                        Button("Apply these local changes") { resolve(conflict,true) }
                    }
                }
                Button("Undo last action") {Task {do {try await store.undo();try await refresh()} catch {model.error = error.localizedDescription}}}
                if let error = model.error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Inbox")
        }.onReceive(NotificationCenter.default.publisher(for:Notification.Name("TheFlowWatchEdit"))) { _ in Task {do {try await refresh()} catch {model.error = error.localizedDescription}} }.task {do {try await refresh()} catch {model.error = error.localizedDescription}}
    }
    private func resolve(_ conflict:Conflict,_ apply:Bool) {Task {do {
        _ = try await store.call(["operation":"resolve_conflict","id":conflict.id,"apply_local":apply],as:Receipt.self)
        try await refresh()
    } catch { model.error = error.localizedDescription }}}
    private func setZone(_ zone:String) { Task {do {
        _ = try await store.call(["operation":"set_timezone","zone":zone],as:Receipt.self)
        try await refresh()
    }catch{model.error = error.localizedDescription}} }
    private func refresh() async throws {model.tasks = try await store.inbox();model.conflicts = try await store.conflicts();model.timezone = try await store.call(["operation":"get_timezone"],as:String.self); model.error = nil
        #if os(iOS)
        await PhoneBridge.shared.refresh()
        #endif
    }
}
@main struct TheFlowApp: App {
    private let store:Store
    init(){
        let store = Store();self.store = store
        #if os(iOS)
        PhoneBridge.shared.start(store)
        #endif
    }
    var body: some Scene {WindowGroup {Inbox(store:store)}}
}
