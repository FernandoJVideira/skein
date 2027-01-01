import QtQuick

// A toggle switch; toggled(bool) fires with the requested state, the owner updates `checked`.
Rectangle {
  id: root

  property bool checked: false
  property bool usable: true // not `enabled`: a disabled item would let clicks through to what is below
  property bool focusable: true // false where the row around it is the keyboard stop

  signal toggled(bool value)

  width: Math.round(36 * Skein.textScale)
  height: Math.round(20 * Skein.textScale)
  radius: height / 2
  color: checked ? Skein.accent : Skein.track

  Behavior on color {
    ColorAnimation {
      duration: Skein.fast
      easing.type: Skein.easing
    }
  }

  Rectangle {
    width: parent.height - 4
    height: width
    radius: width / 2
    y: 2
    x: root.checked ? parent.width - width - 2 : 2
    color: root.checked ? Skein.accentText : Skein.muted

    Behavior on x {
      NumberAnimation {
        duration: Skein.normal
        easing.type: Skein.easing
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: root.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (root.usable) {
      root.toggled(!root.checked);
    }
  }

  FocusRing {
    anchors.margins: -3
    usable: root.usable && root.focusable
    onTriggered: root.toggled(!root.checked)
  }
}
