import QtQuick
import Quickshell.Hyprland

// Coding agent usage: click opens the agents panel. Hidden when no agent is found.
BarItem {
  id: root

  required property var barWindow

  text: Skein.ai && panel.providers.length > 0 ? Skein.glyph(0xf06a9) : ""
  tooltip: panel.summary
  onLeftClicked: panel.toggle()
  onRightClicked: Skein.run("skein-exec skein-agent --pick")

  Connections {
    target: Skein

    function onPanelRequested(name) {
      if (Skein.ai && name === "agents" && (panel.open || root.barWindow.screen.name === Hyprland.focusedMonitor?.name)) {
        panel.toggle();
      }
    }
  }

  AgentsPanel {
    id: panel

    barWindow: root.barWindow
    side: Skein.sectionOf("agents")
  }
}
