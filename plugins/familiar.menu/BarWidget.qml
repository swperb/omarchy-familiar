import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Enterprise: a bigger Start button than the other bar icons, drawn directly
// so the logo can be sized on its own. Left click opens Start, right click
// the full Omarchy menu.
BarWidget {
  id: root
  moduleName: "familiar.menu"

  readonly property real logoSize: Math.round(root.barSize * 0.6)
  readonly property color fg: root.bar ? root.bar.barForeground : Commons.Color.foreground

  implicitWidth: Math.round(root.barSize * 1.25)
  implicitHeight: root.barSize

  // Left click: the Windows-style Start menu (familiar.start). Right click: the
  // full Omarchy menu, like Windows' right-click power-user menu.
  function openStart() {
    if (root.bar) root.bar.run("omarchy-shell shell toggle familiar.start '{}'")
  }
  function openMenu() {
    if (!root.bar) return
    if (!root.bar.shell || typeof root.bar.shell.toggle !== "function" || !root.bar.shell.toggle("omarchy.menu", JSON.stringify({ menu: "root" })))
      root.bar.run("omarchy-shell shell toggle omarchy.menu '{\"menu\":\"root\"}'")
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: Style.space(2)
    radius: Style.space(3)
    color: mouse.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, mouse.pressed ? 0.16 : 0.09) : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  }

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: "\ue900"
    font.family: "omarchy"
    font.pixelSize: root.logoSize
    color: mouse.containsMouse ? Commons.Color.accent : root.fg
    scale: mouse.pressed ? 0.9 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    onClicked: function(event) {
      if (event.button === Qt.RightButton) root.openMenu()
      else root.openStart()
    }
  }
}
