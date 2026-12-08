import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A Windows 11 style Start menu for Omarchy. Opens above the Start button at
// the bottom left: a search box, pinned apps, an alphabetical "All apps" list,
// the Omarchy menu's sections as Settings tiles, and a footer with the user's
// name and power options. Typing searches apps and settings; arrows move,
// Enter opens, Escape closes. Pinned apps live in
// ~/.config/omarchy/start-menu.json ({"pinned": ["desktop-id", ...]}).
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property var appLibrary: root.shell ? root.shell.appLibrary : null

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ── Lifecycle ───────────────────────────────────────────────────────
  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    root.query = ""
    root.view = payload.view === "all" ? "all" : "home"
    root.selected = 0
    root.powerOpen = false
    root.contextApp = null
    root.refreshApps()
    root.opened = true
    focusTimer.restart()
  }
  function close() { root.opened = false; root.powerOpen = false; root.contextApp = null }
  function refresh() { root.refreshApps(); pinnedFile.reload(); return "ok" }
  function ping() { return "ok" }

  Timer { id: focusTimer; interval: 30; onTriggered: searchInput.forceActiveFocus() }

  // ── Data ────────────────────────────────────────────────────────────
  property string query: ""
  property string view: "home"          // home | all
  property int selected: 0
  property bool powerOpen: false
  property var contextApp: null
  property point contextAt: Qt.point(0, 0)
  readonly property bool searching: root.query.trim().length > 0

  readonly property var defaultPinned: [
    "omarchy-browser", "folio", "omarchy-terminal", "omawrite", "omacalc"
  ]
  property var pinnedIds: root.defaultPinned

  FileView {
    id: pinnedFile
    path: Quickshell.env("HOME") + "/.config/omarchy/start-menu.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var data = JSON.parse(text())
        if (data && Array.isArray(data.pinned)) root.pinnedIds = data.pinned.map(function(id) { return String(id) }).slice(0, 48)
      } catch (e) { }
    }
  }

  function savePinned(list) {
    root.pinnedIds = list
    pinnedFile.setText(JSON.stringify({ pinned: list }, null, 2) + "\n")
  }
  function isPinned(id) { return root.pinnedIds.indexOf(id) >= 0 }
  function togglePin(id) {
    var list = root.pinnedIds.slice()
    var at = list.indexOf(id)
    if (at >= 0) list.splice(at, 1)
    else list.push(id)
    root.savePinned(list)
  }

  property var allApps: []
  function refreshApps() {
    if (!root.appLibrary) { root.allApps = []; return }
    var rows = root.appLibrary.sortedEntries("")
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var entry = rows[i].entry
      if (!entry || !entry.id) continue
      out.push({ id: String(entry.id), name: String(root.appLibrary.entryName(entry) || entry.name || entry.id), icon: String(entry.icon || "") })
    }
    out.sort(function(a, b) { return a.name.localeCompare(b.name) })
    root.allApps = out
    allModel.clear()
    for (var j = 0; j < out.length; j++) allModel.append({ appId: out[j].id, name: out[j].name, appIcon: out[j].icon })
  }
  ListModel { id: allModel }
  Connections {
    target: root.appLibrary
    ignoreUnknownSignals: true
    function onAppsChanged() { root.refreshApps() }
  }

  function appById(id) {
    for (var i = 0; i < root.allApps.length; i++) if (root.allApps[i].id === id) return root.allApps[i]
    var entry = DesktopEntries.byId(id)
    return entry ? { id: String(entry.id), name: String(entry.name || id), icon: String(entry.icon || "") } : null
  }

  readonly property var pinnedApps: {
    var _ = root.allApps.length
    var out = []
    for (var i = 0; i < root.pinnedIds.length; i++) {
      var app = root.appById(root.pinnedIds[i])
      if (app) out.push(app)
    }
    return out
  }

  // Omarchy's own apps carry icon names no icon theme has; show the icon
  // theme's (Fluent's) nearest equivalents, as the taskbar does.
  readonly property var iconMap: ({
    "folio": "system-file-manager",
    "omarchy-browser": "web-browser",
    "omarchy-terminal": "org.gnome.Terminal",
    "omawrite": "org.gnome.TextEditor",
    "omacalc": "org.gnome.Calculator"
  })
  function iconFor(app) {
    if (!app) return ""
    var mapped = root.iconMap[app.id]
    if (mapped) {
      var themed = Quickshell.iconPath(mapped, true)
      if (themed) return themed
    }
    if (root.appLibrary && app.icon) return root.appLibrary.iconSource(app.icon)
    return Quickshell.iconPath(app.icon || app.id, "application-x-executable")
  }

  // The Omarchy menu's sections, as Settings tiles. Each opens that section
  // of the full Omarchy menu.
  readonly property var settingsTiles: [
    { route: "setup", glyph: "\u{E615}", key: "s.setup" },
    { route: "appearance", glyph: "\u{F03D8}", key: "s.appearance" },
    { route: "update", glyph: "\u{F021}", key: "s.update" },
    { route: "install", glyph: "\u{F0249}", key: "s.install" },
    { route: "remove", glyph: "\u{F0B4C}", key: "s.remove" },
    { route: "trigger", glyph: "\u{F14DE}", key: "s.trigger" },
    { route: "learn", glyph: "\u{F09D1}", key: "s.learn" },
    { route: "system", glyph: "\u{F011}", key: "s.system" }
  ]

  // Search: apps by relevance, then matching settings.
  readonly property var results: {
    if (!root.searching) return []
    var q = root.query.trim()
    var out = []
    if (root.appLibrary) {
      var rows = root.appLibrary.sortedEntries(q)
      for (var i = 0; i < rows.length && out.length < 7; i++) {
        var entry = rows[i].entry
        if (!entry || !entry.id) continue
        out.push({ kind: "app", id: String(entry.id), name: String(root.appLibrary.entryName(entry) || entry.name), icon: String(entry.icon || ""),
                   sub: strings.t("apps") })
      }
    }
    var lower = q.toLowerCase()
    for (var j = 0; j < root.settingsTiles.length; j++) {
      var tile = root.settingsTiles[j]
      var label = strings.t(tile.key), desc = strings.t(tile.key + ".d")
      if (label.toLowerCase().indexOf(lower) >= 0 || desc.toLowerCase().indexOf(lower) >= 0 || tile.route.indexOf(lower) >= 0)
        out.push({ kind: "setting", route: tile.route, glyph: tile.glyph, name: label, sub: strings.t("settings") + " · " + desc })
    }
    return out
  }
  onResultsChanged: root.selected = 0

  // ── Actions ─────────────────────────────────────────────────────────
  function launchApp(app) {
    if (!app) return
    root.close()
    if (root.appLibrary) root.appLibrary.launch(app.id, app.name)
    else Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", app.id + ".desktop"])
  }
  function openSection(route) {
    root.close()
    Util.execArgv(["omarchy-shell", "shell", "toggle", "omarchy.menu", JSON.stringify({ menu: route })])
  }
  function run(argv) { root.close(); Util.execArgv(argv) }
  function activateResult(item) {
    if (!item) return
    if (item.kind === "app") root.launchApp(item)
    else root.openSection(item.route)
  }

  // ── Look ────────────────────────────────────────────────────────────
  readonly property color fg: Commons.Color.popups.text
  readonly property color cardColor: Qt.rgba(0.17, 0.17, 0.17, 1)
  readonly property color footerColor: Qt.rgba(0.13, 0.13, 0.13, 1)
  function tint(a) { return Qt.rgba(root.fg.r, root.fg.g, root.fg.b, a) }
  readonly property string uiFont: Style.font.family
  readonly property int cardWidth: Style.space(620)
  readonly property int cardHeight: Style.space(640)

  property string userName: Quickshell.env("USER") || ""
  Process {
    running: true
    command: ["bash", "-c", "getent passwd \"$USER\" | cut -d: -f5 | cut -d, -f1"]
    stdout: StdioCollector {
      onStreamFinished: { var n = String(text || "").trim(); if (n.length > 0 && n.length < 80) root.userName = n }
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "familiar-start"

    // Click anywhere outside the card to close, as on Windows.
    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    Rectangle {
      id: card
      width: Math.min(root.cardWidth, panel.width - Style.space(24))
      height: Math.min(root.cardHeight, panel.height - Style.bar.sizeHorizontal - Style.space(24))
      x: Style.space(10)
      readonly property real restY: panel.height - Style.bar.sizeHorizontal - Style.space(10) - height
      y: root.opened ? restY : restY + Style.space(24)
      opacity: root.opened ? 1 : 0
      Behavior on y { NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
      Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      radius: Style.space(8)
      color: root.cardColor
      border.width: 1
      border.color: root.tint(0.10)
      clip: true

      // Swallow clicks so they don't reach the close-on-outside area.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: { root.powerOpen = false; root.contextApp = null }
      }

      // ── Search box ────────────────────────────────────────────────
      Rectangle {
        id: searchBox
        x: Style.space(28); y: Style.space(24)
        width: parent.width - Style.space(56)
        height: Style.space(36)
        radius: height / 2
        color: Qt.rgba(0.11, 0.11, 0.11, 1)
        border.width: 1
        border.color: searchInput.activeFocus ? Commons.Color.accent : root.tint(0.12)

        Text {
          id: searchGlyph
          anchors.verticalCenter: parent.verticalCenter
          x: Style.space(14)
          text: "\u{F0349}"
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: Style.font.title
          color: root.tint(0.7)
        }
        TextInput {
          id: searchInput
          anchors.verticalCenter: parent.verticalCenter
          x: searchGlyph.x + searchGlyph.width + Style.space(10)
          width: parent.width - x - Style.space(14)
          color: root.fg
          font.family: root.uiFont
          font.pixelSize: Style.font.body
          selectionColor: Commons.Color.accent
          clip: true
          text: root.query
          onTextChanged: if (text !== root.query) root.query = text
          Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: searchInput.text.length === 0
            text: strings.t("search")
            textFormat: Text.PlainText
            color: root.tint(0.5)
            font: searchInput.font
          }
          Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Escape) {
              if (root.powerOpen || root.contextApp) { root.powerOpen = false; root.contextApp = null }
              else if (root.searching) root.query = ""
              else if (root.view === "all") root.view = "home"
              else root.close()
              event.accepted = true
            } else if (root.searching && event.key === Qt.Key_Down) {
              root.selected = Math.min(root.results.length - 1, root.selected + 1); event.accepted = true
            } else if (root.searching && event.key === Qt.Key_Up) {
              root.selected = Math.max(0, root.selected - 1); event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              if (root.searching) root.activateResult(root.results[root.selected])
              event.accepted = true
            }
          }
        }
      }

      // ── Body ──────────────────────────────────────────────────────
      Item {
        id: body
        x: Style.space(28)
        y: searchBox.y + searchBox.height + Style.space(20)
        width: parent.width - Style.space(56)
        height: footer.y - y - Style.space(8)

        // Home: Pinned + Omarchy settings
        Item {
          anchors.fill: parent
          visible: !root.searching && root.view === "home"

          Text {
            id: pinnedHeader
            text: strings.t("pinned")
            textFormat: Text.PlainText
            color: root.fg
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          PillButton {
            anchors.right: parent.right
            anchors.verticalCenter: pinnedHeader.verticalCenter
            label: strings.t("allApps") + "  \u{F0142}"
            onClicked: root.view = "all"
          }

          Grid {
            id: pinnedGrid
            y: pinnedHeader.height + Style.space(14)
            width: parent.width
            columns: 6
            rowSpacing: Style.space(6)
            readonly property real cell: width / columns
            Repeater {
              model: root.pinnedApps.slice(0, 18)
              delegate: Rectangle {
                id: tile
                required property var modelData
                width: pinnedGrid.cell
                height: Style.space(84)
                radius: Style.space(5)
                color: tileMouse.containsMouse ? root.tint(0.08) : "transparent"
                Image {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(12)
                  width: Style.space(34); height: width
                  sourceSize.width: width * 2; sourceSize.height: height * 2
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  source: root.iconFor(tile.modelData)
                }
                Text {
                  anchors.horizontalCenter: parent.horizontalCenter
                  y: Style.space(54)
                  width: parent.width - Style.space(8)
                  horizontalAlignment: Text.AlignHCenter
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: tile.modelData.name
                  color: root.fg
                  font.family: root.uiFont
                  font.pixelSize: Style.font.caption
                }
                MouseArea {
                  id: tileMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.LeftButton | Qt.RightButton
                  cursorShape: Qt.PointingHandCursor
                  onClicked: function(mouse) {
                    if (mouse.button === Qt.RightButton) {
                      root.contextApp = tile.modelData
                      root.contextAt = tile.mapToItem(card, mouse.x, mouse.y)
                    } else root.launchApp(tile.modelData)
                  }
                }
              }
            }
          }

          Text {
            id: omarchyHeader
            y: pinnedGrid.y + Math.max(pinnedGrid.height, Style.space(84)) + Style.space(18)
            text: strings.t("omarchy")
            textFormat: Text.PlainText
            color: root.fg
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Grid {
            id: settingsGrid
            y: omarchyHeader.y + omarchyHeader.height + Style.space(10)
            width: parent.width
            columns: 2
            rowSpacing: Style.space(2)
            Repeater {
              model: root.settingsTiles
              delegate: Rectangle {
                id: srow
                required property var modelData
                width: settingsGrid.width / 2
                height: Style.space(48)
                radius: Style.space(5)
                color: srowMouse.containsMouse ? root.tint(0.08) : "transparent"
                Text {
                  x: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(26)
                  horizontalAlignment: Text.AlignHCenter
                  text: srow.modelData.glyph
                  font.family: "JetBrainsMono Nerd Font"
                  font.pixelSize: Style.font.heading
                  color: Commons.Color.accent
                }
                Column {
                  x: Style.space(46)
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - x - Style.space(8)
                  Text {
                    width: parent.width; elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: strings.t(srow.modelData.key)
                    color: root.fg
                    font.family: root.uiFont
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    width: parent.width; elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: strings.t(srow.modelData.key + ".d")
                    color: root.tint(0.6)
                    font.family: root.uiFont
                    font.pixelSize: Style.font.caption
                  }
                }
                MouseArea {
                  id: srowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.openSection(srow.modelData.route)
                }
              }
            }
          }
        }

        // All apps: alphabetical, with letter headers.
        Item {
          anchors.fill: parent
          visible: !root.searching && root.view === "all"

          Text {
            id: allHeader
            text: strings.t("allApps")
            textFormat: Text.PlainText
            color: root.fg
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          PillButton {
            anchors.right: parent.right
            anchors.verticalCenter: allHeader.verticalCenter
            label: "\u{F0141}  " + strings.t("back")
            onClicked: root.view = "home"
          }
          ListView {
            id: allList
            y: allHeader.height + Style.space(12)
            width: parent.width
            height: parent.height - y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: allModel
            section.property: "name"
            section.criteria: ViewSection.FirstCharacter
            section.delegate: Text {
              required property string section
              height: Style.space(30)
              verticalAlignment: Text.AlignBottom
              leftPadding: Style.space(10)
              bottomPadding: Style.space(4)
              textFormat: Text.PlainText
              text: section.toUpperCase()
              color: Commons.Color.accent
              font.family: root.uiFont
              font.pixelSize: Style.font.body
              font.bold: true
            }
            delegate: AppRow {
              required property string appId
              required property string name
              required property string appIcon
              width: allList.width
              app: ({ id: appId, name: name, icon: appIcon })
              subtitle: ""
            }
          }
        }

        // Search results
        Item {
          anchors.fill: parent
          visible: root.searching

          Text {
            id: resultsHeader
            text: root.results.length > 0 ? strings.t("bestMatch") : strings.t("noResults").arg(root.query.trim())
            textFormat: Text.PlainText
            color: root.fg
            font.family: root.uiFont
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Column {
            y: resultsHeader.height + Style.space(12)
            width: parent.width
            spacing: Style.space(2)
            Repeater {
              model: root.results
              delegate: AppRow {
                required property var modelData
                required property int index
                width: parent.width
                app: modelData
                subtitle: modelData.sub
                highlighted: index === root.selected
                big: index === 0
              }
            }
          }
        }
      }

      // ── Footer: user and power ────────────────────────────────────
      Rectangle {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Style.space(60)
        color: root.footerColor
        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: root.tint(0.08) }

        Rectangle {
          id: userChip
          x: Style.space(28)
          anchors.verticalCenter: parent.verticalCenter
          height: Style.space(40)
          width: userRow.width + Style.space(20)
          radius: Style.space(5)
          color: userMouse.containsMouse ? root.tint(0.08) : "transparent"
          Row {
            id: userRow
            x: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(12)
            Rectangle {
              width: Style.space(30); height: width; radius: width / 2
              color: Commons.Color.accent
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.userName.length > 0 ? root.userName.charAt(0).toUpperCase() : "?"
                color: "#0b0b0b"
                font.family: root.uiFont
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.userName
              color: root.fg
              font.family: root.uiFont
              font.pixelSize: Style.font.body
            }
          }
          MouseArea {
            id: userMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openSection("setup")
          }
        }

        Row {
          anchors.right: parent.right
          anchors.rightMargin: Style.space(22)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          GlyphButton {
            glyph: "\u{F0493}"
            tip: strings.t("settings")
            onClicked: root.openSection("root")
          }
          GlyphButton {
            id: powerButton
            glyph: "\u{F0425}"
            tip: strings.t("power")
            onClicked: root.powerOpen = !root.powerOpen
          }
        }
      }

      // ── Power flyout ──────────────────────────────────────────────
      Rectangle {
        visible: root.powerOpen
        width: Style.space(180)
        height: powerColumn.height + Style.space(12)
        x: parent.width - width - Style.space(18)
        y: footer.y - height - Style.space(4)
        radius: Style.space(6)
        color: Qt.rgba(0.15, 0.15, 0.15, 1)
        border.width: 1
        border.color: root.tint(0.12)
        Column {
          id: powerColumn
          x: Style.space(6); y: Style.space(6)
          width: parent.width - Style.space(12)
          MenuRow { glyph: "\u{F023}"; label: strings.t("lock"); onClicked: root.run(["omarchy-system-lock"]) }
          MenuRow { glyph: "\u{F04B2}"; label: strings.t("sleep"); onClicked: root.run(["systemctl", "suspend"]) }
          MenuRow { glyph: "\u{F0343}"; label: strings.t("logout"); onClicked: root.run(["omarchy-system", "logout"]) }
          MenuRow { glyph: "\u{F0709}"; label: strings.t("restart"); onClicked: root.run(["omarchy-system", "reboot"]) }
          MenuRow { glyph: "\u{F0425}"; label: strings.t("shutdown"); onClicked: root.run(["omarchy-system", "shutdown"]) }
        }
      }

      // ── App context menu (right click) ────────────────────────────
      Rectangle {
        visible: !!root.contextApp
        width: Style.space(190)
        height: ctxColumn.height + Style.space(12)
        x: Math.min(root.contextAt.x, card.width - width - Style.space(8))
        y: Math.min(root.contextAt.y, card.height - height - Style.space(8))
        radius: Style.space(6)
        color: Qt.rgba(0.15, 0.15, 0.15, 1)
        border.width: 1
        border.color: root.tint(0.12)
        Column {
          id: ctxColumn
          x: Style.space(6); y: Style.space(6)
          width: parent.width - Style.space(12)
          MenuRow { glyph: "\u{F0544}"; label: strings.t("open"); onClicked: root.launchApp(root.contextApp) }
          MenuRow {
            glyph: "\u{F0403}"
            label: root.contextApp && root.isPinned(root.contextApp.id) ? strings.t("unpinFromStart") : strings.t("pinToStart")
            onClicked: { root.togglePin(root.contextApp.id); root.contextApp = null }
          }
        }
      }
    }
  }

  // ── Small building blocks ──────────────────────────────────────────
  component PillButton: Rectangle {
    id: pill
    property string label: ""
    signal clicked()
    height: Style.space(26)
    width: pillText.implicitWidth + Style.space(20)
    radius: Style.space(4)
    color: pillMouse.containsMouse ? root.tint(0.12) : root.tint(0.06)
    Text {
      id: pillText
      anchors.centerIn: parent
      text: pill.label
      textFormat: Text.PlainText
      color: root.fg
      font.family: root.uiFont
      font.pixelSize: Style.font.caption
    }
    MouseArea { id: pillMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pill.clicked() }
  }

  component GlyphButton: Rectangle {
    id: gb
    property string glyph: ""
    property string tip: ""
    signal clicked()
    width: Style.space(40); height: Style.space(40)
    radius: Style.space(5)
    color: gbMouse.containsMouse ? root.tint(0.08) : "transparent"
    Text {
      anchors.centerIn: parent
      text: gb.glyph
      font.family: "JetBrainsMono Nerd Font"
      font.pixelSize: Style.font.heading
      color: root.fg
    }
    MouseArea { id: gbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: gb.clicked() }
  }

  component MenuRow: Rectangle {
    id: mr
    property string glyph: ""
    property string label: ""
    signal clicked()
    width: parent ? parent.width : 0
    height: Style.space(34)
    radius: Style.space(4)
    color: mrMouse.containsMouse ? root.tint(0.08) : "transparent"
    Text {
      x: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(20)
      text: mr.glyph
      font.family: "JetBrainsMono Nerd Font"
      font.pixelSize: Style.font.body
      color: root.fg
    }
    Text {
      x: Style.space(38)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: mr.label
      color: root.fg
      font.family: root.uiFont
      font.pixelSize: Style.font.body
    }
    MouseArea { id: mrMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mr.clicked() }
  }

  component AppRow: Rectangle {
    id: row
    property var app: null
    property string subtitle: ""
    property bool highlighted: false
    property bool big: false
    height: big ? Style.space(56) : Style.space(40)
    radius: Style.space(5)
    color: highlighted ? root.tint(0.12) : (rowMouse.containsMouse ? root.tint(0.07) : "transparent")
    Image {
      visible: !!row.app && row.app.kind !== "setting"
      x: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: row.big ? Style.space(32) : Style.space(24); height: width
      sourceSize.width: width * 2; sourceSize.height: height * 2
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      source: visible ? root.iconFor(row.app) : ""
    }
    Text {
      visible: !!row.app && row.app.kind === "setting"
      x: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: row.big ? Style.space(32) : Style.space(24)
      horizontalAlignment: Text.AlignHCenter
      text: row.app && row.app.glyph ? row.app.glyph : ""
      font.family: "JetBrainsMono Nerd Font"
      font.pixelSize: Style.font.heading
      color: Commons.Color.accent
    }
    Column {
      x: row.big ? Style.space(56) : Style.space(46)
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - x - Style.space(10)
      Text {
        width: parent.width; elide: Text.ElideRight
        textFormat: Text.PlainText
        text: row.app ? row.app.name : ""
        color: root.fg
        font.family: root.uiFont
        font.pixelSize: row.big ? Style.font.subtitle : Style.font.body
      }
      Text {
        visible: row.subtitle.length > 0
        width: parent.width; elide: Text.ElideRight
        textFormat: Text.PlainText
        text: row.subtitle
        color: root.tint(0.6)
        font.family: root.uiFont
        font.pixelSize: Style.font.caption
      }
    }
    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (!row.app) return
        if (mouse.button === Qt.RightButton && row.app.kind !== "setting") {
          root.contextApp = row.app
          root.contextAt = row.mapToItem(card, mouse.x, mouse.y)
        } else if (row.app.kind === "setting") root.openSection(row.app.route)
        else root.launchApp(row.app)
      }
    }
  }
}
