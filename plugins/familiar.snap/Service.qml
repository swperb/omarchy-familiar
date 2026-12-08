import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// The outline Windows shows while a window is dragged to a screen edge:
// where it will snap if let go now. Hyprland's drag watcher
// (hypr/familiar.lua) calls show with the target area in layout
// coordinates, and hide when the pointer leaves the edge or the drag ends.
// It takes no keyboard focus and lets every click through.
Item {
  id: root

  property var shell: null

  property bool shown: false
  property rect target: Qt.rect(0, 0, 0, 0)

  IpcHandler {
    target: "familiar.snap"
    function show(x: int, y: int, w: int, h: int): void {
      root.target = Qt.rect(x, y, w, h)
      root.shown = true
    }
    function hide(): void { root.shown = false }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData
      readonly property rect local: Qt.rect(root.target.x - modelData.x, root.target.y - modelData.y, root.target.width, root.target.height)
      readonly property bool onThisScreen: local.x < modelData.width && local.y < modelData.height
                                           && local.x + local.width > 0 && local.y + local.height > 0

      screen: modelData
      visible: preview.opacity > 0
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "familiar-snap"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      // No input region: clicks and the drag go straight through.
      mask: Region {}

      Rectangle {
        id: preview
        readonly property int inset: Style.space(8)
        x: panel.local.x + inset
        y: panel.local.y + inset
        width: Math.max(0, panel.local.width - inset * 2)
        height: Math.max(0, panel.local.height - inset * 2)
        radius: Style.space(8)
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16)
        border.width: Math.max(1, Style.space(2))
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.85)
        opacity: root.shown && panel.onThisScreen ? 1 : 0
        scale: root.shown ? 1 : 0.97

        Behavior on opacity { NumberAnimation { duration: Style.duration(root.shown ? 150 : 110); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(150); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
        Behavior on x { enabled: preview.opacity > 0; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: preview.opacity > 0; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on width { enabled: preview.opacity > 0; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on height { enabled: preview.opacity > 0; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      }
    }
  }
}
