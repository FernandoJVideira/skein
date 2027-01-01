import QtQuick

// Horizontal slider for 0..1 values; emits moved() while dragging.
Item {
  id: root

  property real value: 0
  property real maximum: 1

  signal moved(real value)

  height: 20

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: 4
    radius: height / 2
    color: Skein.track

    Rectangle {
      width: parent.width * Math.min(root.value, root.maximum) / root.maximum
      radius: height / 2
      height: parent.height
      color: Skein.accent
    }
  }

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    x: (root.width - width) * Math.min(root.value, root.maximum) / root.maximum
    radius: width / 2
    width: 12
    height: 12
    color: Skein.foreground
  }

  MouseArea {
    anchors.fill: parent
    onPressed: mouse => root.moved(Math.max(0, Math.min(1, mouse.x / width)) * root.maximum)
    onPositionChanged: mouse => {
      if (pressed) {
        root.moved(Math.max(0, Math.min(1, mouse.x / width)) * root.maximum);
      }
    }
  }

  FocusRing {
    anchors.margins: -2
    steps: true
    onStepped: direction => root.moved(Math.max(0, Math.min(1, root.value / root.maximum + direction * 0.05)) * root.maximum)
  }
}
