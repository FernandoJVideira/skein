import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

// Volume, brightness and microphone popup (replaces SwayOSD).
// qs -c skein ipc call osd display <glyph> <label> <value 0-100, or -1 for none>
Scope {
  id: root

  property string glyph: ""
  property string label: ""
  property real value: -1
  property bool shown: false

  IpcHandler {
    target: "osd"

    function display(glyph: string, label: string, value: real): void {
      root.glyph = glyph;
      root.label = label;
      root.value = value;
      root.shown = true;
      hide.restart();
    }
  }

  Timer {
    id: hide

    interval: 1500
    onTriggered: root.shown = false
  }

  PanelWindow {
    id: window

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    visible: root.shown
    anchors.bottom: true
    margins.bottom: 80
    implicitWidth: Math.min(Skein.px(300), window.screen.width - 2 * Skein.spaceXl)
    implicitHeight: Skein.px(56)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region {}
    WlrLayershell.namespace: "skein-osd"
    WlrLayershell.layer: WlrLayer.Overlay

    Rectangle {
      anchors.fill: parent
      color: Qt.alpha(Skein.background, Skein.glass ? 0.4 : 1)
      radius: Skein.radius
      border.width: 1
      border.color: Skein.line

      Row {
        anchors.fill: parent
        anchors.leftMargin: Skein.spaceL
        anchors.rightMargin: Skein.spaceL
        spacing: Skein.spaceM

        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: root.glyph
          color: Skein.accent
          font.family: Skein.fontFamily
          font.pointSize: Skein.textLarge
        }

        Item {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - Skein.px(30) - Skein.spaceM
          height: Skein.px(28)

          Text {
            visible: root.value < 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            color: Skein.foreground
            font.family: Skein.fontFamily
            font.pointSize: Skein.textTitle
          }

          Column {
            visible: root.value >= 0
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            spacing: Skein.spaceXs

            Text {
              text: `${root.label}  ${Math.round(root.value)}%`
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }

            Rectangle {
              width: parent.width
              height: 4
              radius: height / 2
              color: Skein.track

              Rectangle {
                width: parent.width * Math.min(root.value, 100) / 100
                radius: height / 2
                height: parent.height
                color: Skein.accent
              }
            }
          }
        }
      }
    }
  }
}
