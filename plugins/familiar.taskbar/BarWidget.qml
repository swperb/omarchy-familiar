import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A Windows-style taskbar for the bar: pinned apps, then one button per open
// window (icon + title), the focused one lit and underlined. Clicking a window
// focuses it, clicking the focused one minimizes it, clicking a minimized one
// restores it. Middle click opens a new window of the app; right click opens a
// small menu (new window, pin/unpin, close).
BarWidget {
  id: root
  moduleName: "familiar.taskbar"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var defaultPinned: ["folio", "omarchy-browser", "omarchy-terminal", "omawrite", "omacalc"]
  readonly property var pinned: {
    var list = root.setting("pinned", root.defaultPinned)
    return Array.isArray(list) ? list.map(function(id) { return String(id) }) : root.defaultPinned
  }
  readonly property bool showLabels: root.setting("labels", false) === true
  readonly property int maxButtonWidth: Number(root.setting("maxButtonWidth", 190))
  readonly property int iconSize: Math.round(root.barSize * 0.55)
  readonly property int buttonHeight: root.barSize
  readonly property color fg: root.bar ? root.bar.barForeground : Commons.Color.foreground

  readonly property string minimizedWorkspace: "special:minimized"

  // Terminal and browser launchers stand in for whichever terminal or browser
  // is the default, as they do in Omarchy's dock.
  readonly property var standIns: [
    { id: "omarchy-terminal", category: "TerminalEmulator" },
    { id: "omarchy-browser", category: "WebBrowser" }
  ]

  function entryFor(appId) {
    if (!appId) return null
    return DesktopEntries.heuristicLookup(appId) || DesktopEntries.byId(appId)
  }

  function keyFor(appId) {
    var entry = root.entryFor(appId)
    if (!entry) return String(appId)
    if (root.pinned.indexOf(entry.id) >= 0) return entry.id
    var categories = entry.categories || []
    for (var i = 0; i < root.standIns.length; i++) {
      var s = root.standIns[i]
      if (root.pinned.indexOf(s.id) >= 0 && categories.indexOf(s.category) >= 0) return s.id
    }
    return entry.id
  }

  // Omarchy's own apps carry icon names no icon theme has, so the taskbar maps
  // them to the icon theme's (Fluent's) nearest equivalents. Override or extend
  // with an "icons" object in this widget's shell.json entry.
  readonly property var defaultIconMap: ({
    "folio": "system-file-manager",
    "omarchy-browser": "web-browser",
    "omarchy-terminal": "org.gnome.Terminal",
    "omawrite": "org.gnome.TextEditor",
    "omacalc": "org.gnome.Calculator"
  })
  readonly property var iconMap: {
    var map = Object.assign({}, root.defaultIconMap)
    var extra = root.setting("icons", null)
    if (extra && typeof extra === "object") for (var k in extra) map[k] = String(extra[k])
    return map
  }

  function iconFor(key, appId) {
    var names = []
    if (root.iconMap[key]) names.push(root.iconMap[key])
    if (appId && root.iconMap[appId]) names.push(root.iconMap[appId])
    var entry = DesktopEntries.byId(key) || root.entryFor(appId)
    if (entry && entry.icon) names.push(String(entry.icon))
    if (appId) names.push(String(appId), String(appId).toLowerCase())
    if (key) names.push(String(key))
    if (String(appId || "").indexOf("org.omarchy.") === 0) names.push("omarchy")
    for (var i = 0; i < names.length; i++) {
      var path = Quickshell.iconPath(names[i], true)
      if (path && path.length > 0) return path
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function nameFor(key) {
    var entry = DesktopEntries.byId(key)
    return entry && entry.name ? String(entry.name) : String(key)
  }

  // One entry per button, rebuilt whenever windows or titles change.
  readonly property var buttons: {
    var appsRevision = DesktopEntries.applications.values.length
    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var t = toplevels[i]
      var w = t.wayland
      if (!w || !w.appId) continue
      var wsName = t.workspace ? String(t.workspace.name) : ""
      var minimized = wsName === root.minimizedWorkspace
      // Scratchpads and the Quake console stay off the taskbar.
      if (wsName.indexOf("special:") === 0 && !minimized) continue
      if (w.parent && !minimized) continue
      var address = String(t.address || "")
      if (address && address.indexOf("0x") !== 0) address = "0x" + address
      windows.push({
        kind: "window",
        key: root.keyFor(w.appId),
        appId: String(w.appId),
        title: String(w.title || w.appId),
        address: address,
        minimized: minimized,
        active: !!w.activated && !minimized,
        toplevel: w
      })
    }

    var out = []
    var used = {}
    for (var p = 0; p < root.pinned.length; p++) {
      var id = root.pinned[p]
      if (!DesktopEntries.byId(id)) continue
      var any = false
      for (var j = 0; j < windows.length; j++) {
        if (windows[j].key === id) { out.push(windows[j]); used[j] = true; any = true }
      }
      if (!any) out.push({ kind: "pinned", key: id, appId: "", title: root.nameFor(id), address: "", minimized: false, active: false, toplevel: null })
    }
    for (var k = 0; k < windows.length; k++) if (!used[k]) out.push(windows[k])
    return out
  }

  function launch(key) {
    var entry = DesktopEntries.byId(key)
    if (entry && entry.runInTerminal) {
      var cmd = (entry.command || []).filter(function(word) { return !/^%[a-zA-Z]$/.test(String(word)) })
      Util.execArgv(["omarchy-launch-tui"].concat(cmd))
      return
    }
    if (entry) Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", entry.id + ".desktop"])
    else Util.execArgv(["uwsm-app", "--", String(key)])
  }

  function dispatchFor(address, expr) {
    Hyprland.dispatch(expr.replace("%W", "window = \"address:" + address + "\""))
  }

  function bringForward(item) {
    if (!/^0x[0-9a-f]+$/i.test(item.address)) { if (item.toplevel) item.toplevel.activate(); return }
    // A minimized window rises back from the taskbar (win-restore animates it).
    if (item.minimized) {
      Util.execArgv([Quickshell.env("HOME") + "/.local/share/omarchy-familiar/bin/win-restore", item.address])
      return
    }
    root.dispatchFor(item.address, "hl.dsp.focus({ %W })")
    root.dispatchFor(item.address, "hl.dsp.window.alter_zorder({ mode = \"top\", %W })")
  }

  function minimize(item) {
    if (/^0x[0-9a-f]+$/i.test(item.address)) Util.execArgv([Quickshell.env("HOME") + "/.local/share/omarchy-familiar/bin/win-minimize", item.address])
  }

  function clicked(item) {
    if (item.kind === "pinned") root.launch(item.key)
    else if (item.active) root.minimize(item)
    else root.bringForward(item)
  }

  function setPinned(list) {
    Util.execArgv(["omarchy", "bar", "set", root.moduleName, "pinned", JSON.stringify(list), "--json"])
  }

  function togglePin(key) {
    var list = root.pinned.slice()
    var at = list.indexOf(key)
    if (at >= 0) list.splice(at, 1)
    else list.push(key)
    root.setPinned(list)
  }

  // ── Context menu ────────────────────────────────────────────────────
  property var menuItem: null
  property bool popupOpen: false
  function close() { popupOpen = false }

  implicitHeight: root.barSize
  implicitWidth: row.implicitWidth
  visible: !root.vertical

  Row {
    id: row
    height: parent.height
    spacing: Style.space(2)

    Repeater {
      model: root.buttons

      delegate: Item {
        id: button
        required property var modelData
        readonly property bool hasWindow: modelData.kind === "window"
        readonly property bool labelled: root.showLabels && hasWindow

        height: root.buttonHeight
        width: labelled
          ? Math.min(root.maxButtonWidth, Style.space(8) + root.iconSize + Style.space(7) + label.implicitWidth + Style.space(10))
          : root.iconSize + Style.space(22)

        // Windows 11 style: a soft rounded tint around the icon for the focused
        // window (and on hover), inset from the bar's edges.
        Rectangle {
          anchors.fill: parent
          anchors.topMargin: Style.space(4)
          anchors.bottomMargin: Style.space(4)
          anchors.leftMargin: Style.space(2)
          anchors.rightMargin: Style.space(2)
          radius: Style.space(5)
          color: button.modelData.active
            ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, mouse.containsMouse ? 0.17 : 0.12)
            : (mouse.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.08) : "transparent")
          Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
        }

        Image {
          id: icon
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: -2
          x: button.labelled ? Style.space(8) : (parent.width - width) / 2
          width: root.iconSize
          height: root.iconSize
          sourceSize.width: root.iconSize * 2
          sourceSize.height: root.iconSize * 2
          fillMode: Image.PreserveAspectFit
          smooth: true
          asynchronous: true
          source: root.iconFor(button.modelData.key, button.modelData.appId)
          opacity: button.modelData.minimized ? 0.6 : 1
        }

        Text {
          id: label
          visible: button.labelled
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: -1
          x: icon.x + icon.width + Style.space(7)
          width: Math.max(0, button.width - x - Style.space(8))
          textFormat: Text.PlainText
          text: button.modelData.title
          elide: Text.ElideRight
          color: root.fg
          opacity: button.modelData.minimized ? 0.6 : 0.92
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
        }

        // Running indicator under the icon: a short grey dash for open windows,
        // a wider accent pill for the focused one (Windows 11 style).
        Rectangle {
          visible: button.hasWindow
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(5)
          anchors.horizontalCenter: parent.horizontalCenter
          height: Math.max(3, Style.space(3))
          radius: height / 2
          width: button.modelData.active ? Math.round(root.iconSize * 0.6) : Math.max(6, Style.space(6))
          color: button.modelData.active ? Commons.Color.accent : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.55)
          Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
        }

        MouseArea {
          id: mouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(event) {
            if (root.bar) root.bar.hideTooltip(button)
            if (event.button === Qt.MiddleButton) root.launch(button.modelData.key)
            else if (event.button === Qt.RightButton) { root.menuItem = button.modelData; root.popupOpen = true }
            else root.clicked(button.modelData)
          }
          onEntered: if (root.bar) root.bar.showTooltip(button,
            button.modelData.kind === "pinned" ? strings.t("launch").arg(button.modelData.title) : button.modelData.title)
          onExited: if (root.bar) root.bar.hideTooltip(button)
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(220))
    contentHeight: popup.fittedContentHeight(menuColumn.implicitHeight)

    Column {
      id: menuColumn
      width: parent.width
      spacing: Style.space(2)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.menuItem ? root.nameFor(root.menuItem.key) : ""
        elide: Text.ElideRight
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        bottomPadding: Style.space(4)
      }
      PopupMenuRow {
        text: strings.t("newWindow")
        onTriggered: { root.launch(root.menuItem.key); root.close() }
      }
      PopupMenuRow {
        text: root.menuItem && root.pinned.indexOf(root.menuItem.key) >= 0 ? strings.t("unpin") : strings.t("pin")
        onTriggered: { root.togglePin(root.menuItem.key); root.close() }
      }
      PopupMenuRow {
        visible: !!root.menuItem && root.menuItem.kind === "window"
        text: root.menuItem && root.menuItem.minimized ? strings.t("restore") : strings.t("minimize")
        onTriggered: {
          if (root.menuItem.minimized) root.bringForward(root.menuItem)
          else root.minimize(root.menuItem)
          root.close()
        }
      }
      PopupMenuRow {
        visible: !!root.menuItem && root.menuItem.kind === "window"
        text: strings.t("close")
        onTriggered: { if (root.menuItem.toplevel) root.menuItem.toplevel.close(); root.close() }
      }
    }
  }
}
