import QtQuick
import Quickshell
import Quickshell.Hyprland

// Hyprland workspaces on this bar's monitor, with 1-5 always shown unless
// another monitor owns them (e.g. 6-10 pinned to the second screen).
Item {
  id: root

  required property var screen

  readonly property var monitor: Hyprland.monitorFor(screen)
  readonly property var persistent: [1, 2, 3, 4, 5]

  readonly property var workspaceIds: {
    const ids = new Set(persistent.filter(id => {
      const ws = Hyprland.workspaces.values.find(w => w.id === id);
      return !ws || !ws.monitor || ws.monitor === monitor;
    }));
    for (const ws of Hyprland.workspaces.values) {
      if (ws.id > 0 && (!ws.monitor || ws.monitor === monitor)) {
        ids.add(ws.id);
      }
    }
    return Array.from(ids).sort((a, b) => a - b);
  }

  // The listed workspace this screen shows, 0 for none
  readonly property int activeId: {
    const id = monitor?.activeWorkspace?.id ?? 0;
    return workspaceIds.includes(id) ? id : 0;
  }

  implicitWidth: numbers.implicitWidth
  height: parent ? parent.height : Skein.barHeight

  function label(id: int): string {
    if (id >= 1 && id <= 9) {
      return String(id);
    }
    return id === 10 ? "0" : Skein.glyph(0xea71);
  }

  Row {
    id: numbers

    height: parent.height

    Repeater {
      model: root.workspaceIds

      BarItem {
        required property int modelData

        readonly property var workspace: Hyprland.workspaces.values.find(ws => ws.id === modelData) ?? null
        readonly property bool active: modelData === root.activeId

        // Selected: full strength and underlined. With windows: muted. Empty: fainter still.
        text: root.label(modelData)
        opacity: active ? 1 : Skein.mutedStrength
        dimmed: !active && (workspace === null || workspace.toplevels.values.length === 0)
        onLeftClicked: Hyprland.dispatch(`workspace ${modelData}`)
      }
    }
  }

  // One line for all numbers, which glides when another one is selected
  Rectangle {
    id: line

    // By index, as a number is never wider than minModuleWidth and new delegates are not placed yet
    readonly property int target: root.workspaceIds.indexOf(root.activeId) * Skein.minModuleWidth + Math.round((Skein.minModuleWidth - width) / 2)
    property int shownId: 0

    function place(): void {
      const moved = shownId !== 0 && shownId !== root.activeId && root.visible;
      shownId = root.activeId;
      glide.stop();
      if (moved && shownId !== 0) {
        glide.to = target;
        glide.start();
      } else {
        x = target;
      }
    }

    visible: root.activeId !== 0
    y: Math.round(root.height / 2) + Skein.px(8)
    width: Skein.px(8)
    height: Skein.px(2)
    color: Skein.foreground

    // Later, so that both values are up to date
    onTargetChanged: Qt.callLater(place)
    Component.onCompleted: Qt.callLater(place)

    Connections {
      target: root

      function onActiveIdChanged(): void {
        Qt.callLater(line.place);
      }
    }

    NumberAnimation {
      id: glide

      target: line
      property: "x"
      duration: Skein.normal
      easing.type: Skein.easing
    }
  }
}
