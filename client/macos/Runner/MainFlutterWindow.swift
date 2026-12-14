import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSToolbarDelegate, NSDraggingDestination {
  private static let newTaskID = NSToolbarItem.Identifier("TheFlow.NewTask")
  private static let searchID = NSToolbarItem.Identifier("TheFlow.Search")
  private static let appearanceID = NSToolbarItem.Identifier("TheFlow.Appearance")
  private static let detailsID = NSToolbarItem.Identifier("TheFlow.Details")
  private static let mailTransfer = NSPasteboard.PasteboardType(
    "com.apple.mail.PasteboardTypeMessageTransfer"
  )
  private var toolbarChannel: FlutterMethodChannel?
  private var forecastCalendar: ForecastCalendarBridge?
  private var noteDropChannel: FlutterMethodChannel?
  private var noteDropArea: (id: Int, bounds: NSRect)?
  private var draggedEmail: (sequence: Int, urls: [String])?
  private let appearanceMenu = NSMenu(title: "Appearance")
  private weak var detailsButton: NSButton?
  private var detailsEnabled = false
  private var detailsOpen = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.titleVisibility = .hidden
    self.setFrame(windowFrame, display: true)
    forecastCalendar = ForecastCalendarBridge(messenger: flutterViewController.engine.binaryMessenger)
    SyncKeychain.register(messenger: flutterViewController.engine.binaryMessenger)
    ReminderBridge.shared.register(messenger: flutterViewController.engine.binaryMessenger)
    DocumentBridge.shared.register(messenger: flutterViewController.engine.binaryMessenger)

    let timeZoneChannel = FlutterMethodChannel(
      name: "theflow/device_timezone",
      binaryMessenger: flutterViewController.engine.binaryMessenger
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
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    linksChannel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let value = call.arguments as? String,
            let url = Self.noteLink(value) else {
        result(false)
        return
      }
      result(NSWorkspace.shared.open(url))
    }
    let dropsChannel = FlutterMethodChannel(
      name: "theflow/note_drops",
      binaryMessenger: flutterViewController.engine.binaryMessenger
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
          id, NSRect(x: bounds[0], y: bounds[1], width: bounds[2], height: bounds[3])
        )
      } else if self.noteDropArea?.id == id {
        self.noteDropArea = nil
      }
      result(nil)
    }
    registerForDraggedTypes([.URL, Self.mailTransfer])
    let channel = FlutterMethodChannel(name: "theflow/window_toolbar",
                                       binaryMessenger: flutterViewController.engine.binaryMessenger)
    toolbarChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "configure":
        guard let mode = call.arguments as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.configureToolbar(mode: mode)
        result(true)
      case "setDetailsState":
        guard let state = call.arguments as? [String: Bool],
              let enabled = state["enabled"], let open = state["open"] else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.detailsEnabled = enabled
        self.detailsOpen = open
        self.updateDetailsButton()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  private static func messageLink(_ value: String) -> URL? {
    guard value.lowercased().hasPrefix("message:") else { return nil }
    let suffix = value.dropFirst("message:".count)
    let encoded = suffix.hasPrefix("//") ? suffix.dropFirst(2) : suffix
    guard let id = String(encoded).removingPercentEncoding,
          id.range(of: #"^<[^<>\s@]+@[^<>\s@]+>$"#, options: .regularExpression) != nil,
          id.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    var link = URLComponents()
    link.scheme = "message"
    link.path = id
    return link.url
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

  private func dropTarget(_ sender: NSDraggingInfo) -> Int? {
    guard let area = noteDropArea, let view = contentViewController?.view else { return nil }
    let point = view.convert(sender.draggingLocation, from: nil)
    let flutterPoint = NSPoint(
      x: point.x - view.bounds.minX,
      y: view.isFlipped ? point.y - view.bounds.minY : view.bounds.maxY - point.y
    )
    return area.bounds.contains(flutterPoint) ? area.id : nil
  }

  private func emailURLs(_ sender: NSDraggingInfo) -> [String] {
    let sequence = sender.draggingSequenceNumber
    if let drag = draggedEmail, drag.sequence == sequence { return drag.urls }
    let board = sender.draggingPasteboard
    var urls = (board.pasteboardItems ?? []).compactMap { $0.string(forType: .URL) }
      .compactMap(Self.messageLink)
    if urls.isEmpty {
      let objects = board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
      urls = objects.compactMap { Self.messageLink($0.absoluteString) }
    }
    let links = urls.map(\.absoluteString)
    draggedEmail = (sequence, links)
    return links
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard dropTarget(sender) != nil, !emailURLs(sender).isEmpty else { return [] }
    let offered = sender.draggingSourceOperationMask
    if offered.contains(.link) { return .link }
    if offered.contains(.copy) { return .copy }
    return offered.intersection(.generic)
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    draggedEmail = nil
  }

  func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    !draggingUpdated(sender).isEmpty
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    defer { draggedEmail = nil }
    guard let id = dropTarget(sender), let channel = noteDropChannel else { return false }
    let urls = emailURLs(sender)
    guard !urls.isEmpty else { return false }
    channel.invokeMethod("emailDropped", arguments: ["id": id, "urls": urls])
    return true
  }

  private func configureToolbar(mode: String) {
    if toolbar == nil {
      for (value, label) in [("system", "System"), ("light", "Light"), ("dark", "Dark")] {
        let choice = appearanceMenu.addItem(withTitle: label, action: #selector(selectAppearance(_:)),
                                            keyEquivalent: "")
        choice.representedObject = value
        choice.target = self
      }
      let bar = NSToolbar(identifier: "TheFlow.Window")
      bar.delegate = self
      bar.displayMode = .iconOnly
      if #available(macOS 13.0, *) {
        bar.centeredItemIdentifiers = [Self.newTaskID]
      } else {
        bar.centeredItemIdentifier = Self.newTaskID
      }
      toolbarStyle = .unifiedCompact
      toolbar = bar
    }
    for item in appearanceMenu.items {
      item.state = (item.representedObject as? String) == mode ? .on : .off
    }
    switch mode {
    case "dark": appearance = NSAppearance(named: .darkAqua)
    case "light": appearance = NSAppearance(named: .aqua)
    default: appearance = nil
    }
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.flexibleSpace, Self.newTaskID, .flexibleSpace, Self.searchID, Self.appearanceID, Self.detailsID]
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarDefaultItemIdentifiers(toolbar)
  }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
               willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    switch id {
    case Self.newTaskID:
      let item = NSToolbarItem(itemIdentifier: id)
      let button = NSButton(title: "New Task", target: self, action: #selector(newTask))
      button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
      button.imagePosition = .imageLeading
      button.bezelStyle = .toolbar
      item.view = button
      item.label = "New Task"
      item.toolTip = "New Task (⌘N)"
      item.visibilityPriority = .high
      return item
    case Self.searchID:
      let item = NSToolbarItem(itemIdentifier: id)
      item.label = "Search"
      item.toolTip = "Search (⌘F)"
      item.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")
      item.target = self
      item.action = #selector(openSearch)
      return item
    case Self.appearanceID:
      let item = NSMenuToolbarItem(itemIdentifier: id)
      item.label = "Appearance"
      item.toolTip = "Appearance"
      item.image = NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: "Appearance")
      item.menu = appearanceMenu
      return item
    case Self.detailsID:
      let item = NSToolbarItem(itemIdentifier: id)
      let button = NSButton(
        image: NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "Details")
          ?? NSImage(),
        target: self,
        action: #selector(toggleDetails)
      )
      button.setButtonType(.pushOnPushOff)
      button.bezelStyle = .toolbar
      button.setAccessibilityLabel("Details")
      item.view = button
      item.label = "Details"
      item.autovalidates = false
      item.visibilityPriority = .high
      detailsButton = button
      updateDetailsButton()
      return item
    default:
      return nil
    }
  }

  @objc private func newTask() {
    toolbarChannel?.invokeMethod("newTask", arguments: nil)
  }

  @objc private func openSearch() {
    toolbarChannel?.invokeMethod("search", arguments: nil)
  }

  private func updateDetailsButton() {
    detailsButton?.isEnabled = detailsEnabled
    detailsButton?.state = detailsOpen ? .on : .off
    detailsButton?.toolTip = detailsOpen ? "Hide Details (⌘I)" : "Show Details (⌘I)"
  }

  @objc private func toggleDetails() {
    // The inspector can stay open when validation prevents an edit from saving.
    updateDetailsButton()
    toolbarChannel?.invokeMethod("toggleDetails", arguments: nil)
  }

  func showSettings() {
    toolbarChannel?.invokeMethod("settings", arguments: nil)
  }

  @objc private func selectAppearance(_ sender: NSMenuItem) {
    toolbarChannel?.invokeMethod("selectAppearance", arguments: sender.representedObject)
  }
}
