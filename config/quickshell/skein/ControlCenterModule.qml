import QtQuick
import Quickshell
import Quickshell.Hyprland

// The Control Center button: network, Bluetooth, sound, display and quick switches in one panel
BarItem {
  id: root

  required property var barWindow

  text: Skein.glyph(0xf0521)
  tooltip: "Control Center"
  onLeftClicked: panel.toggle()
  onRightClicked: Quickshell.execDetached(["qs", "-c", "skein", "ipc", "call", "settings", "page", "menubar"])

  Connections {
    target: Skein

    function onPanelRequested(name) {
      if (name === "controlcenter" && (panel.open || root.barWindow.screen.name === Hyprland.focusedMonitor?.name)) {
        panel.toggle();
      }
    }
  }

  ControlCenterPanel {
    id: panel

    barWindow: root.barWindow
    side: Skein.sectionOf("controlcenter")
  }
}
