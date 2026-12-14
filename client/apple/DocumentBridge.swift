import Foundation
import UniformTypeIdentifiers

#if os(macOS)
import FlutterMacOS
import Quartz
#else
import Flutter
import QuickLook
#endif

final class DocumentBridge: NSObject {
  static let shared = DocumentBridge()
  private let types = [UTType.pdf] + ["doc", "docx"].compactMap { UTType(filenameExtension: $0) }

  #if os(macOS)
  private var window: NSWindow?
  #else
  private var pending: FlutterResult?
  private var document: NSURL?
  private var presenter: UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    return scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
  }
  #endif

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "theflow/documents", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      switch call.method {
      case "pick": pick(result)
      case "preview":
        guard let path = call.arguments as? String else { result(false); return }
        let url = URL(fileURLWithPath: path)
        guard ["pdf", "doc", "docx"].contains(url.pathExtension.lowercased()),
              FileManager.default.isReadableFile(atPath: path) else { result(false); return }
        result(preview(url))
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func pick(_ result: @escaping FlutterResult) {
    #if os(macOS)
    let panel = NSOpenPanel()
    panel.allowedContentTypes = types
    panel.prompt = "Attach Copy"
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.begin { response in result(response == .OK ? panel.url?.path : nil) }
    #else
    guard let host = presenter, host.presentedViewController == nil, pending == nil else {
      result(FlutterError(code: "busy", message: "Close the other dialog and try again.", details: nil))
      return
    }
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = self
    pending = result
    host.present(picker, animated: true)
    #endif
  }

  private func preview(_ url: URL) -> Bool {
    #if os(macOS)
    let frame = NSRect(x: 0, y: 0, width: 720, height: 740)
    guard let view = QLPreviewView(frame: frame, style: .normal) else { return false }
    let panel = window ?? NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.title = url.lastPathComponent
    view.previewItem = url as NSURL
    panel.contentView = view
    if window == nil { panel.center() }
    window = panel
    panel.makeKeyAndOrderFront(nil)
    #else
    guard let host = presenter, host.presentedViewController == nil,
          QLPreviewController.canPreview(url as NSURL) else { return false }
    document = url as NSURL
    let preview = QLPreviewController()
    preview.dataSource = self
    host.present(preview, animated: true)
    #endif
    return true
  }
}

#if os(iOS)
extension DocumentBridge: UIDocumentPickerDelegate, QLPreviewControllerDataSource {
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    pending?(urls.first?.path)
    pending = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    document!
  }
}
#endif
