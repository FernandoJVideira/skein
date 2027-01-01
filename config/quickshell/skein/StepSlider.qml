import QtQuick

// Slider with a fixed number of stops, drawn as segments; released() fires with the chosen stop.
Item {
  id: root

  property int stops: 2
  property int index: 0 // selected stop
  property bool dragging: false
  property int liveIndex: index

  signal released(int index)

  height: 24

  function stopAt(x: real): int {
    return Math.max(0, Math.min(root.stops - 1, Math.round(x / width * (root.stops - 1))));
  }

  Row {
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    spacing: Skein.spaceXs

    Repeater {
      model: root.stops - 1

      Rectangle {
        required property int index

        width: (parent.width - (root.stops - 2) * Skein.spaceXs) / (root.stops - 1)
        height: 4
        radius: height / 2
        color: index < (root.dragging ? root.liveIndex : root.index) ? Skein.accent : Skein.track
      }
    }
  }

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    x: (root.width - width) * (root.dragging ? root.liveIndex : root.index) / (root.stops - 1)
    radius: width / 2
    width: 12
    height: 12
    color: Skein.foreground
  }

  MouseArea {
    anchors.fill: parent
    onPressed: mouse => {
      root.dragging = true;
      root.liveIndex = root.stopAt(mouse.x);
    }
    onPositionChanged: mouse => {
      if (pressed) {
        root.liveIndex = root.stopAt(mouse.x);
      }
    }
    onReleased: {
      root.dragging = false;
      root.released(root.liveIndex);
    }
  }

  FocusRing {
    anchors.margins: -2
    steps: true
    onStepped: direction => {
      const next = Math.max(0, Math.min(root.stops - 1, root.index + direction));
      if (next !== root.index) {
        root.released(next);
      }
    }
  }
}
