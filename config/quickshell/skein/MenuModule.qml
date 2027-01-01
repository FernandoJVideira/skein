import QtQuick
import Quickshell.Hyprland

// Skein's logo: click for the system menu, right click for a terminal.
BarItem {
  id: root

  required property var barWindow

  text: Skein.glyph(0xf1ce)
  logo: `file://${Skein.skeinPath}/default/branding/skein-logo.png`
  tooltip: "Skein menu"
  onLeftClicked: menu.toggle()
  onRightClicked: Skein.run("xdg-terminal-exec")

  Connections {
    target: Skein

    function onPanelRequested(name) {
      if (name === "menu" && (menu.open || root.barWindow.screen.name === Hyprland.focusedMonitor?.name)) {
        menu.toggle();
      }
    }
  }

  SystemMenuPanel {
    id: menu

    barWindow: root.barWindow
    side: Skein.sectionOf("menu")
  }
}
