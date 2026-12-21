import AppKit
import SwiftUI

@main
enum MacWimApp {
  @MainActor
  static func main() {
    let app = NSApplication.shared
    let delegate = MacWimDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
    withExtendedLifetime(delegate) {}
  }
}

@MainActor
final class MacWimDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let state = MacWimState()
  private var item: NSStatusItem?
  private var preferences: NSWindow?

  func applicationDidFinishLaunching(_ notification: Notification) {
    installAppMenu()
    state.onAccessNeeded = { [weak self] in
      self?.state.preferencesTab = .general
      self?.showSettings()
    }
    state.onMenuBarChange = { [weak self] visible in self?.showStatusItem(visible) }
    showStatusItem(state.settings.showsMenuBar)
    state.start()
    if !state.settings.enabled || !state.access.granted { showSettings() }
  }

  func applicationDidBecomeActive(_ notification: Notification) { state.refreshPermission() }

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    state.screenConfigurationChanged()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    showSettings()
    return true
  }

  func applicationWillTerminate(_ notification: Notification) { state.shutDown() }

  func windowWillClose(_ notification: Notification) {
    state.finishRecording()
  }

  @objc private func showSettings() {
    if preferences == nil {
      let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 820, height: 590),
        styleMask: [.titled, .closable, .resizable],
        backing: .buffered, defer: false)
      window.title = "macWim Settings"
      window.minSize = CGSize(width: 630, height: 470)
      window.isReleasedWhenClosed = false
      window.contentViewController = NSHostingController(rootView: PreferencesView(state: state))
      window.delegate = self
      window.center()
      window.setFrameAutosaveName("macWim Settings")
      preferences = window
    }
    state.refreshPermission()
    NSApp.activate()
    preferences?.makeKeyAndOrderFront(nil)
  }

  private func installAppMenu() {
    let main = NSMenu()
    let root = NSMenuItem()
    let menu = NSMenu(title: "macWim")
    let settings = NSMenuItem(
      title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
    settings.target = self
    menu.addItem(settings)
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit macWim", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    root.submenu = menu
    main.addItem(root)
    NSApp.mainMenu = main
  }

  private func showStatusItem(_ visible: Bool) {
    if !visible {
      if let item { NSStatusBar.system.removeStatusItem(item) }
      item = nil
      return
    }
    guard item == nil else { return }
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let mark = NSImage(
      systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "macWim")
    mark?.isTemplate = true
    status.button?.image = mark
    status.button?.toolTip = "macWim"
    let menu = NSMenu()
    let settings = NSMenuItem(
      title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
    settings.target = self
    menu.addItem(settings)
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit macWim", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    status.menu = menu
    item = status
  }
}
