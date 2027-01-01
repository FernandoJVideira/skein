import QtQuick
import Quickshell
import Quickshell.Wayland

// Dropdown panel under the bar. A transparent full-screen
// layer catches clicks outside the panel, and Escape closes it.
PanelWindow {
  id: root

  required property var barWindow
  property bool open: false
  property real progress: 0 // 0 closed, 1 open
  readonly property Region noClicks: Region {}
  property int panelWidth: 340
  property string side: "right" // left, center or right, as the item that opens it; "" means right
  default property alias content: body.data

  function toggle(): void {
    open = !open;
  }

  screen: barWindow.screen
  // Stays until the closing animation ends
  visible: open || progress > 0
  mask: open ? null : noClicks
  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "skein-panel"
  WlrLayershell.layer: WlrLayer.Overlay
  // Not Exclusive: that would take over the pointer, and clicks on other monitors would never arrive
  WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.AllButtons
    onClicked: root.open = false
  }

  // Clicks on the other monitors close the panel too
  Variants {
    model: Quickshell.screens.filter(screen => screen !== root.barWindow.screen)

    PanelWindow {
      required property var modelData

      screen: modelData
      visible: root.open
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "skein-panel-dismiss"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: root.open = false
      }
    }
  }

  Rectangle {
    id: frame

    anchors.top: parent.top
    // x and not anchors: a side that changes would leave the width stretched between two of them
    x: {
      switch (root.side) {
      case "left":
        return Skein.spaceS;
      case "center":
        return Math.round((parent.width - width) / 2);
      default:
        return parent.width - width - Skein.spaceS;
      }
    }
    anchors.topMargin: Skein.barHeight + Skein.barInset + Skein.spaceXs
    width: root.panelWidth
    height: body.implicitHeight + 2 * Skein.spaceM
    color: Qt.alpha(Skein.background, Skein.glass ? 0.3 : 1)
    radius: Skein.radius
    border.width: 1
    border.color: Skein.line
    focus: true

    readonly property Item focused: Window.activeFocusItem
    onFocusedChanged: reveal(focused)

    // Scrolls the lists inside the panel so the focused control shows
    function reveal(item: Item): void {
      for (let view = item?.parent; view && view !== frame; view = view.parent) {
        if (view.contentItem && view.contentY !== undefined) {
          const y = item.mapToItem(view.contentItem, 0, 0).y;
          view.contentY = Math.max(0, Math.min(y, Math.max(view.contentY, y + item.height - view.height)));
        }
      }
    }

    // Up and Down walk the controls, as Tab does; panels with keys of their own take them first
    Keys.onPressed: event => {
      if ((event.key === Qt.Key_Up || event.key === Qt.Key_Down) && focused && !(focused instanceof TextInput) && (focused === frame || focused.activeFocusOnTab)) {
        focused.nextItemInFocusChain(event.key === Qt.Key_Down)?.forceActiveFocus(Qt.TabFocusReason);
        event.accepted = true;
      }
    }

    // A shortcut, so Escape closes the panel whatever has the focus
    Shortcut {
      sequence: "Escape"
      enabled: root.open
      onActivated: root.open = false
    }

    // Fades and slides in, and back out the same way
    opacity: root.progress
    transform: Translate {
      y: -8 * (1 - root.progress)
    }

    // Not a Behavior, whose duration may still be the other direction's when it starts
    NumberAnimation {
      id: move

      target: root
      property: "progress"
      easing.type: Skein.easing
    }

    Connections {
      target: root

      function onOpenChanged(): void {
        if (root.open) {
          Skein.panelOpening(root);
        } else if (frame.focused?.activeFocusOnTab) {
          // Nothing is marked the next time it opens
          frame.forceActiveFocus();
        }
        move.stop();
        move.to = root.open ? 1 : 0;
        move.duration = root.open ? Skein.normal : Skein.fast;
        move.start();
      }
    }

    Connections {
      target: Skein

      function onPanelOpening(panel): void {
        if (panel !== root) {
          root.open = false;
        }
      }
    }

    MouseArea {
      anchors.fill: parent
    }

    Column {
      id: body

      x: Skein.spaceM
      y: Skein.spaceM
      width: parent.width - 2 * Skein.spaceM
      spacing: Skein.spaceS
    }
  }
}
