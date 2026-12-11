import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow, NSToolbarDelegate {
  private static let newTaskID = NSToolbarItem.Identifier("TheFlow.NewTask")
  private static let searchID = NSToolbarItem.Identifier("TheFlow.Search")
  private static let appearanceID = NSToolbarItem.Identifier("TheFlow.Appearance")
  private var toolbarChannel: FlutterMethodChannel?
  private let appearanceMenu = NSMenu(title: "Appearance")

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.titleVisibility = .hidden
    self.setFrame(windowFrame, display: true)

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
    let channel = FlutterMethodChannel(name: "theflow/window_toolbar",
                                       binaryMessenger: flutterViewController.engine.binaryMessenger)
    toolbarChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, call.method == "configure",
            let mode = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.configureToolbar(mode: mode)
      result(true)
    }
    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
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
    [.flexibleSpace, Self.newTaskID, .flexibleSpace, Self.searchID, Self.appearanceID]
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

  @objc private func selectAppearance(_ sender: NSMenuItem) {
    toolbarChannel?.invokeMethod("selectAppearance", arguments: sender.representedObject)
  }
}
