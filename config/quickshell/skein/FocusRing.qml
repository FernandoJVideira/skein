import QtQuick

// Makes its parent a keyboard stop, marked while it has the keyboard. A click gives it no focus, so it leaves no mark.
Rectangle {
  id: ring

  property bool usable: true
  property bool steps: false // Left and Right give stepped()

  signal triggered(bool enter) // Space or Enter
  signal stepped(int direction)

  anchors.fill: parent
  activeFocusOnTab: usable
  radius: parent?.radius ?? Skein.radiusInner
  color: "transparent"
  border.width: activeFocus ? 2 : 0
  border.color: Skein.accent

  Keys.onPressed: event => {
    if (ring.steps && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
      ring.stepped(event.key === Qt.Key_Left ? -1 : 1);
    } else if ([Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
      if (!event.isAutoRepeat) {
        ring.triggered(event.key !== Qt.Key_Space);
      }
    } else {
      return;
    }
    event.accepted = true;
  }
}
