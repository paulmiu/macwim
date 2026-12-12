import AppKit
import SwiftUI

struct ApplicationsView: View {
  let state: MacWimState
  @State private var search = ""
  @State private var shortcutsOnly = false
  @State private var apps: [AppRow] = []

  private struct AppRow: Identifiable {
    let id: String
    let name: String
    let iconURL: URL?
  }

  var body: some View {
    let rows = visibleApps
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        TextField("Filter applications", text: $search)
          .textFieldStyle(.roundedBorder)
        Toggle("Shortcuts only", isOn: $shortcutsOnly)
          .toggleStyle(.checkbox)
      }
      .padding(.horizontal)
      .padding(.top, 12)
      Table(rows) {
        TableColumn(Column.application.title) { app in
          HStack(spacing: 7) {
            if let icon = app.iconURL {
              Image(nsImage: NSWorkspace.shared.icon(forFile: icon.path))
                .resizable().frame(width: 20, height: 20)
            }
            Text(app.name).lineLimit(1)
          }
        }
        .width(min: 128, ideal: 148)
        TableColumn(Column.shortcut.title) { app in
          ShortcutButton(
            state: state, action: "app:" + app.id, chord: state.appRule(app.id).shortcut)
        }
        .width(min: 70, ideal: 78)
        TableColumn(Column.toggle.title) { app in
          setting(.toggle, app, \.toggle)
        }
        .width(min: 100, ideal: 104)
        TableColumn(Column.hide.title) { app in
          setting(.hide, app, \.autoHide)
        }
        .width(min: 72, ideal: 76)
        TableColumn(Column.move.title) { app in
          setting(.move, app, \.move)
        }
        .width(min: 78, ideal: 80)
        TableColumn(Column.switchSpace.title) { app in
          setting(.switchSpace, app, \.switchesSpaces)
        }
        .width(min: 84, ideal: 88)
        TableColumn(Column.placement.title) { app in
          Picker(
            "Window placement for \(app.name)",
            selection: Binding(
              get: { state.appRule(app.id).placement },
              set: { placement in state.updateRule(app.id) { $0.placement = placement } })
          ) {
            Text("Default").tag(nil as WindowPlacement?)
            ForEach(WindowPlacement.allCases, id: \.self) { placement in
              Text(placement.title).tag(Optional(placement))
            }
          }
          .pickerStyle(.menu)
          .labelsHidden()
          .accessibilityLabel("Window placement for \(app.name)")
          .controlSize(.small)
          .help(help(for: .placement))
        }
        .width(min: 104, ideal: 110)
      }
      .background {
        HeaderTooltips(tips: Dictionary(uniqueKeysWithValues: Column.allCases.map {
          ($0.title, help(for: $0))
        }))
      }
      .overlay {
        if rows.isEmpty {
          Text(search.isEmpty && shortcutsOnly ? "No apps with shortcuts" : "No matching applications")
            .foregroundStyle(.secondary)
            .allowsHitTesting(false)
        }
      }
    }
    .onAppear { reload() }
    .onDisappear { state.finishRecording() }
  }

  private enum Column: String, CaseIterable {
    case application = "Application"
    case shortcut = "Shortcut"
    case toggle = "Toggle visibility"
    case hide = "Auto-hide"
    case move = "Auto-move"
    case switchSpace = "Auto-switch"
    case placement = "Placement"

    var title: String { "\(rawValue)  ⓘ" }
  }

  private func help(for column: Column) -> String {
    switch column {
    case .application:
      "Apps with shortcuts appear first. Filter by app name or bundle identifier."
    case .shortcut:
      "Click a shortcut or Record to set a new shortcut. Press Delete to clear it or Escape to cancel."
    case .toggle:
      "Press the shortcut again while the window has focus to hide the entire app."
    case .hide:
      "Hide the entire app when you switch Spaces on a display where it has a window."
    case .move:
      if state.settings.displayTarget == .mousePointer {
        "Move the window to the display under the pointer when you use its shortcut."
      } else {
        "Move the window to the focused window’s display. If no window has focus, use the display under the pointer."
      }
    case .switchSpace:
      "If no window is available here, go to the Space of the app’s last used window. If none are open, open one here."
    case .placement:
      "Size and position the window when you show it. Default keeps its usual size and position."
    }
  }

  private var visibleApps: [AppRow] {
    let rules = state.settings.applications
    var assigned: [AppRow] = []
    var unassigned: [AppRow] = []
    for app in apps where matches(app) {
      if rules[app.id]?.shortcut != nil {
        assigned.append(app)
      } else if !shortcutsOnly {
        unassigned.append(app)
      }
    }
    return assigned + unassigned
  }

  private func matches(_ app: AppRow) -> Bool {
    search.isEmpty || app.name.localizedCaseInsensitiveContains(search)
      || app.id.localizedCaseInsensitiveContains(search)
  }

  private func setting(
    _ column: Column, _ app: AppRow, _ key: WritableKeyPath<ApplicationRule, Bool>
  ) -> some View {
    Toggle(
      column.rawValue,
      isOn: Binding(
        get: { state.appRule(app.id)[keyPath: key] },
        set: { value in state.updateRule(app.id) { $0[keyPath: key] = value } })
    )
    .labelsHidden()
    .accessibilityLabel("\(column.rawValue) for \(app.name)")
    .help(help(for: column))
  }

  private func reload() {
    let manager = FileManager.default
    let roots = [
      URL(filePath: "/Applications"), URL(filePath: "/System/Applications"),
      URL(filePath: "/System/Applications/Utilities"),
      manager.homeDirectoryForCurrentUser.appending(path: "Applications"),
    ]
    var rows: [String: AppRow] = [:]
    func add(_ url: URL, named preferredName: String? = nil) {
      guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
        id != Bundle.main.bundleIdentifier
      else { return }
      let name =
        preferredName ?? (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        ?? url.deletingPathExtension().lastPathComponent
      rows[id] = AppRow(id: id, name: name, iconURL: url)
    }
    for root in roots {
      let children =
        (try? manager.contentsOfDirectory(
          at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
      for url in children where url.pathExtension == "app" { add(url) }
    }
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
      if let url = app.bundleURL { add(url, named: app.localizedName) }
    }
    for id in state.settings.applications.keys where rows[id] == nil {
      if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { add(url) }
      if rows[id] == nil { rows[id] = AppRow(id: id, name: id, iconURL: nil) }
    }
    apps = rows.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

// SwiftUI table headers accept Text only, so attach help to the native columns.
private struct HeaderTooltips: NSViewRepresentable {
  let tips: [String: String]

  func makeNSView(context: Context) -> Anchor { Anchor() }

  func updateNSView(_ view: Anchor, context: Context) {
    view.tips = tips
  }

  final class Anchor: NSView {
    var tips: [String: String] = [:] {
      didSet { if tips != oldValue { needsLayout = true } }
    }

    override func layout() {
      super.layout()
      var ancestor = superview
      while let container = ancestor {
        if install(in: container) { return }
        ancestor = container.superview
      }
    }

    private func install(in view: NSView) -> Bool {
      if let table = view as? NSTableView {
        let columns = table.tableColumns
        guard columns.count == tips.count, columns.allSatisfy({ tips[$0.title] != nil })
        else { return false }
        for column in columns where column.headerToolTip != tips[column.title] {
          column.headerToolTip = tips[column.title]
        }
        return true
      }
      return view.subviews.contains { install(in: $0) }
    }
  }
}
