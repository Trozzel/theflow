import Foundation
import Security

#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

enum SyncKeychain {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "theflow/sync_keychain", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        guard let server = call.arguments as? String else {
          result(invalidArguments())
          return
        }
        var query = item(for: server)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        switch status {
        case errSecSuccess:
          if let data = value as? Data, let token = String(data: data, encoding: .utf8) {
            result(token)
          } else {
            result(keychainError(errSecDecode))
          }
        case errSecItemNotFound:
          result(nil)
        default:
          result(keychainError(status))
        }
      case "write":
        guard let arguments = call.arguments as? [String: String],
              let server = arguments["server"],
              let token = arguments["token"], !token.isEmpty else {
          result(invalidArguments())
          return
        }
        let query = item(for: server)
        let data = Data(token.utf8)
        var newItem = query
        newItem[kSecValueData as String] = data
        #if !os(macOS)
        newItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        let status = SecItemAdd(newItem as CFDictionary, nil)
        let saved = status == errSecDuplicateItem
          ? SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
          : status
        if saved == errSecSuccess {
          result(nil)
        } else {
          result(keychainError(saved))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func item(for server: String) -> [String: Any] {
    // The ad-hoc-signed Mac build uses the local login keychain.
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "app.theflow.theflow.sync",
      kSecAttrAccount as String: server,
    ]
  }

  private static func invalidArguments() -> FlutterError {
    FlutterError(code: "invalid_arguments", message: "Missing sync credentials.", details: nil)
  }

  private static func keychainError(_ status: OSStatus) -> FlutterError {
    FlutterError(code: "keychain", message: "Keychain operation failed.", details: Int(status))
  }
}
