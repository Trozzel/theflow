import Foundation

extension Store {
    func conflicts() throws -> [Conflict] {
        let envelope=try JSONSerialization.jsonObject(with:requestData(["operation":"conflicts"])) as? [String:Any]
        guard let actions=envelope?["result"] as? [[String:Any]] else {throw URLError(.cannotParseResponse)}
        return try actions.map { action in
            guard let id=action["id"] as? String else {throw URLError(.cannotParseResponse)}
            let data=try JSONSerialization.data(withJSONObject:action["changes"] ?? [],options:[.prettyPrinted,.sortedKeys])
            return Conflict(id:id,details:String(decoding:data,as:UTF8.self))
        }
    }

    func undo() throws { _ = try call(["operation":"undo"],as:Receipt.self) }

    func sync(address:String,token:String) async throws {
        guard let server=URL(string:address),server.scheme=="https",server.host != nil,!token.isEmpty else {
            throw NSError(domain:"Sync",code:1,userInfo:[NSLocalizedDescriptionKey:"Enter an HTTPS server URL and access token."])
        }
        let actions=server.appendingPathComponent("v1/actions")
        func exchange(_ url:URL,body:Data?=nil) async throws -> (Data,Int) {
            var request=URLRequest(url:url)
            request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
            if let body {request.httpMethod="POST";request.httpBody=body;request.setValue("application/json",forHTTPHeaderField:"Content-Type")}
            let (data,response)=try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse else {throw URLError(.badServerResponse)}
            guard http.statusCode==200 || (body != nil && http.statusCode==409) else {
                throw NSError(domain:"Sync",code:http.statusCode,userInfo:[NSLocalizedDescriptionKey:"Server returned HTTP \(http.statusCode)"])
            }
            return (data,http.statusCode)
        }
        while true {
            let cursor=try call(["operation":"sync_cursor"],as:Int64.self)
            let (data,_) = try await exchange(actions.appending(queryItems:[URLQueryItem(name:"after",value:String(cursor))]))
            guard let entries=try JSONSerialization.jsonObject(with:data) as? [[String:Any]] else {throw URLError(.cannotParseResponse)}
            for entry in entries {_ = try call(["operation":"accept_entry","entry":entry],as:Receipt.self)}
            if entries.count==100 {continue}
            let envelope=try JSONSerialization.jsonObject(with:requestData(["operation":"pending_actions"])) as? [String:Any]
            guard let pending=envelope?["result"] as? [[String:Any]] else {throw URLError(.cannotParseResponse)}
            guard let first=pending.first else {break}
            let (_,status)=try await exchange(actions,body:JSONSerialization.data(withJSONObject:first))
            if status==409 && entries.isEmpty {
                // Pull once more in case another device pushed since the last GET.
                let (latest,_)=try await exchange(actions.appending(queryItems:[URLQueryItem(name:"after",value:String(cursor))]))
                guard let items=try JSONSerialization.jsonObject(with:latest) as? [[String:Any]],!items.isEmpty else {throw NSError(domain:"Sync",code:409,userInfo:[NSLocalizedDescriptionKey:"Conflicting action retained locally."])}
            }
        }
    }
}

struct Conflict: Identifiable {let id:String; let details:String}
