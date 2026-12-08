import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Windows 11 style Quick Settings. One button on the bar shows network,
// volume and battery; clicking it opens a flyout with toggle tiles (Wi-Fi,
// Bluetooth, Night light, Do not disturb, Stay awake, Sound output),
// brightness and volume sliders, and the battery level. A tile's › opens
// Omarchy's full panel for it (Wi-Fi networks, Bluetooth devices, ...),
// which live in the bar's hidden-icons drawer. Scroll on the button to
// change the volume, as on Windows.
BarWidget {
  id: root
  moduleName: "familiar.quick"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property color fg: root.bar ? root.bar.barForeground : Commons.Color.foreground
  function tint(a) { return Qt.rgba(root.fg.r, root.fg.g, root.fg.b, a) }
  readonly property string glyphFont: "JetBrainsMono Nerd Font"

  // ── Services ────────────────────────────────────────────────────────
  readonly property var nightlight: root.bar && root.bar.shell ? root.bar.shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var notifications: root.bar && root.bar.shell ? root.bar.shell.firstPartyServiceFor("omarchy.notifications") : null
  readonly property var idle: root.bar && root.bar.shell ? root.bar.shell.firstPartyServiceFor("omarchy.idle") : null

  // Network
  readonly property var netDevices: Networking.devices ? Networking.devices.values : []
  function deviceOf(type) {
    for (var i = 0; i < root.netDevices.length; i++) if (root.netDevices[i] && root.netDevices[i].type === type) return root.netDevices[i]
    return null
  }
  readonly property var wifiDevice: root.deviceOf(DeviceType.Wifi)
  readonly property var wiredDevice: root.deviceOf(DeviceType.Wired)
  readonly property bool wired: !!root.wiredDevice && root.wiredDevice.connected
  readonly property var wifiNetwork: {
    var list = root.wifiDevice && root.wifiDevice.networks ? root.wifiDevice.networks.values : []
    for (var i = 0; i < list.length; i++) if (list[i] && list[i].connected) return list[i]
    return null
  }
  readonly property bool wifiOn: Networking.wifiEnabled === true
  readonly property string ssid: root.wifiNetwork ? String(root.wifiNetwork.name || root.wifiNetwork.ssid || "") : ""
  readonly property real signal: {
    var s = root.wifiNetwork ? Number(root.wifiNetwork.signalStrength || 0) : 0
    return s <= 1 ? s * 100 : s
  }
  readonly property string netGlyph: {
    if (root.wired) return "\u{F0200}"
    if (!root.wifiOn) return "\u{F05AA}"
    if (!root.wifiNetwork) return "\u{F092E}"
    var s = root.signal
    return s >= 60 ? "\u{F0928}" : s >= 40 ? "\u{F0925}" : s >= 15 ? "\u{F0922}" : "\u{F091F}"
  }

  // Audio
  readonly property var sink: Pipewire.defaultAudioSink
  PwObjectTracker { objects: root.sink ? [root.sink] : [] }
  readonly property real volume: root.sink && root.sink.audio ? root.sink.audio.volume : 0
  readonly property bool muted: root.sink && root.sink.audio ? root.sink.audio.muted : false
  readonly property string volGlyph: root.muted || root.volume <= 0.001 ? "\u{F075F}"
    : root.volume < 0.34 ? "\u{F057F}" : root.volume < 0.67 ? "\u{F0580}" : "\u{F057E}"
  function setVolume(v) { if (root.sink && root.sink.audio) { root.sink.audio.muted = false; root.sink.audio.volume = Math.max(0, Math.min(1, v)) } }
  function toggleMute() { if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted }

  // Battery
  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!root.battery && root.battery.isPresent
  readonly property real batteryLevel: root.hasBattery ? root.battery.percentage : 0
  readonly property bool charging: root.hasBattery && (root.battery.state === UPowerDeviceState.Charging
    || root.battery.state === UPowerDeviceState.FullyCharged || root.battery.state === UPowerDeviceState.PendingCharge)
  readonly property string batteryGlyph: {
    if (!root.hasBattery) return ""
    var charging = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
    var plain = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    var i = Math.max(0, Math.min(9, Math.floor(root.batteryLevel * 10)))
    return root.charging ? charging[i] : plain[i]
  }
  readonly property string batteryText: !root.hasBattery ? "" :
    (root.charging ? strings.t("charging") : strings.t("battery")).arg(Commons.I18n.formatNumber(Math.round(root.batteryLevel * 100)))

  // Bluetooth
  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool btOn: !!root.adapter && root.adapter.enabled
  readonly property var btConnected: {
    var list = Bluetooth.devices ? Bluetooth.devices.values : []
    var out = []
    for (var i = 0; i < list.length; i++) if (list[i] && list[i].connected) out.push(list[i])
    return out
  }

  // Brightness (laptop backlight via brightnessctl; hidden when absent)
  property real brightness: -1
  Process {
    id: brightnessRead
    command: ["brightnessctl", "-m", "-c", "backlight"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parts = String(text || "").trim().split(",")
        var pct = parts.length >= 4 ? parseInt(parts[3], 10) : NaN
        root.brightness = isFinite(pct) ? pct / 100 : -1
      }
    }
  }
  Timer { id: brightnessWrite; interval: 60; property real value: 0
    onTriggered: Util.execArgv(["brightnessctl", "-q", "-c", "backlight", "set", Math.max(1, Math.round(value * 100)) + "%"]) }
  function setBrightness(v) { root.brightness = Math.max(0.01, Math.min(1, v)); brightnessWrite.value = root.brightness; brightnessWrite.restart() }

  // ── Flyout state ───────────────────────────────────────────────────
  property bool popupOpen: false
  // The bar's summon/toggle path (omarchy-shell shell toggle familiar.quick) uses these.
  readonly property bool opened: root.popupOpen
  function open() { root.popupOpen = true }
  function close() { root.popupOpen = false }
  onPopupOpenChanged: if (popupOpen) brightnessRead.running = true

  function openPanel(id) {
    root.close()
    if (root.bar) root.bar.run("omarchy-shell shell toggle " + id)
  }

  // ── Bar button ─────────────────────────────────────────────────────
  implicitHeight: root.barSize
  implicitWidth: pill.width + Style.space(4)
  visible: !root.vertical

  Rectangle {
    id: pill
    anchors.centerIn: parent
    height: root.barSize - Style.space(8)
    width: icons.width + Style.space(20)
    radius: Style.space(5)
    color: root.popupOpen ? root.tint(0.13) : (mouse.containsMouse ? root.tint(0.08) : "transparent")
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    Row {
      id: icons
      anchors.centerIn: parent
      spacing: Style.space(11)
      Repeater {
        model: [root.netGlyph, root.volGlyph, root.batteryGlyph].filter(function(g) { return g !== "" })
        delegate: Text {
          required property string modelData
          text: modelData
          font.family: root.glyphFont
          font.pixelSize: Style.font.title
          color: root.fg
        }
      }
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    onClicked: function(event) {
      if (root.bar) root.bar.hideTooltip(root)
      if (event.button === Qt.MiddleButton) root.toggleMute()
      else root.popupOpen = !root.popupOpen
    }
    onWheel: function(wheel) { root.setVolume(root.volume + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)) }
    onEntered: if (root.bar && !root.popupOpen) root.bar.showTooltip(root,
      [root.wired ? strings.t("ethernet") : (root.ssid || strings.t("notConnected")),
       strings.t("volume") + ": " + (root.muted ? strings.t("off") : Math.round(root.volume * 100) + "%"),
       root.batteryText].filter(function(s) { return s !== "" }).join("\n"))
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  // ── Flyout ─────────────────────────────────────────────────────────
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(flyout.implicitHeight)

    Column {
      id: flyout
      width: parent.width
      spacing: Style.space(14)

      Grid {
        id: tiles
        width: parent.width
        columns: 3
        columnSpacing: Style.space(8)
        rowSpacing: Style.space(12)
        readonly property real tileWidth: (width - columnSpacing * 2) / 3

        Tile {
          glyph: root.wifiOn ? "\u{F0928}" : "\u{F05AA}"
          label: root.wired ? strings.t("ethernet") : strings.t("wifi")
          detail: root.wired ? strings.t("connected") : (!root.wifiOn ? strings.t("off") : (root.ssid || strings.t("notConnected")))
          on: root.wired || root.wifiOn
          panel: "omarchy.network"
          onToggled: Util.execArgv(["omarchy-network-wifi", root.wifiOn ? "off" : "on"])
        }
        Tile {
          glyph: root.btOn ? "\u{F00AF}" : "\u{F00B2}"
          label: strings.t("bluetooth")
          detail: !root.btOn ? strings.t("off") : (root.btConnected.length > 0 ? String(root.btConnected[0].name || strings.t("connected")) : strings.t("on"))
          on: root.btOn
          panel: "omarchy.bluetooth"
          onToggled: if (root.adapter) root.adapter.enabled = !root.adapter.enabled
        }
        Tile {
          glyph: "\u{F04C3}"
          label: strings.t("sound")
          detail: root.sink ? String(root.sink.description || root.sink.nickname || root.sink.name || "") : ""
          on: !root.muted
          panel: "omarchy.audio"
          onToggled: root.toggleMute()
        }
        Tile {
          glyph: "\u{F0594}"
          label: strings.t("nightLight")
          detail: root.nightlight && root.nightlight.enabled ? strings.t("on") : strings.t("off")
          on: !!root.nightlight && root.nightlight.enabled
          onToggled: if (root.nightlight) root.nightlight.setNightlight(!root.nightlight.enabled)
        }
        Tile {
          glyph: "\u{F009B}"
          label: strings.t("dnd")
          detail: root.notifications && root.notifications.doNotDisturb ? strings.t("on") : strings.t("off")
          on: !!root.notifications && root.notifications.doNotDisturb
          onToggled: if (root.notifications) root.notifications.setDoNotDisturb(!root.notifications.doNotDisturb)
        }
        Tile {
          glyph: "\u{F0176}"
          label: strings.t("stayAwake")
          detail: root.idle && root.idle.stayAwake ? strings.t("on") : strings.t("off")
          on: !!root.idle && root.idle.stayAwake
          onToggled: if (root.idle) root.idle.setIdleEnabled(root.idle.stayAwake)
        }
      }

      SliderRow {
        visible: root.brightness >= 0
        glyph: "\u{F00DF}"
        value: Math.max(0, root.brightness)
        onMoved: function(v) { root.setBrightness(v) }
      }
      SliderRow {
        glyph: root.volGlyph
        value: root.muted ? 0 : root.volume
        onMoved: function(v) { root.setVolume(v) }
        onGlyphClicked: root.toggleMute()
      }

      // Footer: battery and settings
      Item {
        width: parent.width
        height: Style.space(34)
        Rectangle { width: parent.width; height: 1; color: Commons.Color.popups.text; opacity: 0.1 }
        Rectangle {
          visible: root.hasBattery
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: Style.space(3)
          height: Style.space(28)
          width: batteryRow.width + Style.space(16)
          radius: Style.space(4)
          color: batteryMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
          Row {
            id: batteryRow
            x: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)
            Text { text: root.batteryGlyph; font.family: root.glyphFont; font.pixelSize: Style.font.title; color: Commons.Color.popups.text }
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.batteryText; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.body }
          }
          MouseArea { id: batteryMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openPanel("omarchy.power") }
        }
        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.verticalCenterOffset: Style.space(3)
          width: Style.space(30); height: Style.space(28); radius: Style.space(4)
          color: gearMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
          Text { anchors.centerIn: parent; text: "\u{F0493}"; font.family: root.glyphFont; font.pixelSize: Style.font.title; color: Commons.Color.popups.text }
          MouseArea {
            id: gearMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { root.close(); if (root.bar) root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"setup\"}'") }
          }
        }
      }
    }
  }

  // ── Building blocks ────────────────────────────────────────────────
  // A Windows-style toggle tile: the rounded button toggles (accent when on);
  // its › part opens the detail panel. Label and state sit underneath.
  component Tile: Item {
    id: tile
    property string glyph: ""
    property string label: ""
    property string detail: ""
    property bool on: false
    property string panel: ""
    signal toggled()
    width: tiles.tileWidth
    height: Style.space(86)

    Rectangle {
      id: face
      width: parent.width
      height: Style.space(46)
      radius: Style.space(5)
      color: tile.on ? Commons.Color.accent : Qt.rgba(1, 1, 1, faceMouse.containsMouse ? 0.12 : 0.07)
      border.width: tile.on ? 0 : 1
      border.color: Qt.rgba(1, 1, 1, 0.08)
      Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        x: tile.panel ? (parent.width - arrow.width) / 2 - width / 2 : (parent.width - width) / 2
        text: tile.glyph
        font.family: root.glyphFont
        font.pixelSize: Style.font.heading
        color: tile.on ? "#0b0b0b" : Commons.Color.popups.text
      }
      MouseArea { id: faceMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.toggled() }

      Rectangle {
        id: arrow
        visible: tile.panel !== ""
        anchors.right: parent.right
        width: tile.panel !== "" ? Style.space(30) : 0
        height: parent.height
        radius: parent.radius
        color: arrowMouse.containsMouse ? Qt.rgba(0, 0, 0, tile.on ? 0.15 : 0) : "transparent"
        Rectangle { width: 1; height: parent.height - Style.space(16); anchors.verticalCenter: parent.verticalCenter; color: tile.on ? Qt.rgba(0, 0, 0, 0.25) : Qt.rgba(1, 1, 1, 0.12) }
        Text {
          anchors.centerIn: parent
          text: "\u{F0142}"
          font.family: root.glyphFont
          font.pixelSize: Style.font.body
          color: tile.on ? "#0b0b0b" : Commons.Color.popups.text
        }
        MouseArea { id: arrowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openPanel(tile.panel) }
      }
    }
    Text {
      y: face.height + Style.space(6)
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: tile.label
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    Text {
      y: face.height + Style.space(22)
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: tile.detail
      color: Commons.Color.popups.text
      opacity: 0.55
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  component SliderRow: Item {
    id: slider
    property string glyph: ""
    property real value: 0
    signal moved(real value)
    signal glyphClicked()
    width: parent ? parent.width : 0
    height: Style.space(30)

    Text {
      id: sliderGlyph
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(26)
      text: slider.glyph
      font.family: root.glyphFont
      font.pixelSize: Style.font.title
      color: Commons.Color.popups.text
      MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: slider.glyphClicked() }
    }
    Item {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      x: sliderGlyph.width + Style.space(8)
      width: parent.width - x - Style.space(40)
      height: Style.space(20)
      Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: Style.space(4); radius: height / 2; color: Qt.rgba(1, 1, 1, 0.18) }
      Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * Math.max(0, Math.min(1, slider.value)); height: Style.space(4); radius: height / 2; color: Commons.Color.accent }
      Rectangle {
        width: Style.space(18); height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        x: track.width * Math.max(0, Math.min(1, slider.value)) - width / 2
        color: "#454545"
        Rectangle { anchors.centerIn: parent; width: dragArea.pressed ? Style.space(8) : Style.space(10); height: width; radius: width / 2; color: Commons.Color.accent }
      }
      MouseArea {
        id: dragArea
        anchors.fill: parent
        anchors.margins: -Style.space(6)
        cursorShape: Qt.PointingHandCursor
        function pick(mx) { slider.moved(Math.max(0, Math.min(1, (mx - Style.space(6)) / track.width))) }
        onPressed: function(m) { pick(m.x) }
        onPositionChanged: function(m) { if (pressed) pick(m.x) }
      }
    }
    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(34)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: Commons.I18n.formatNumber(Math.round(slider.value * 100))
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
  }
}
