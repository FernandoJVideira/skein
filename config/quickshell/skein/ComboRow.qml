import QtQuick

// Label with the current choice; clicking it lists `options` ({label, value}) underneath.
// chosen(value) fires with the picked option's value. `emptyLabel` shows while `current` is empty and matches no option.
Column {
  id: root

  property string label: ""
  property string description: ""
  property var options: []
  property string current: ""
  property string emptyLabel: ""
  property bool open: false

  readonly property string currentLabel: options.find(o => o.value === current)?.label ?? (current || emptyLabel)

  signal chosen(string value)

  function openList(): void {
    root.open = true;
    Skein.dropdownRequested(root, head.parent, root.options, root.current);
  }

  width: parent ? parent.width : 0

  SettingsRow {
    label: root.label
    description: root.description

    Rectangle {
      width: Math.max(Math.round(120 * Skein.textScale), currentText.implicitWidth + 2 * Skein.spaceXl)
      height: Math.round(26 * Skein.textScale)
      radius: Skein.radiusInner
      color: head.containsMouse || root.open ? Skein.hover : Skein.card

      Behavior on color {
        ColorAnimation {
          duration: Skein.fast
          easing.type: Skein.easing
        }
      }
      border.width: 1
      border.color: Skein.lineStrong

      Text {
        id: currentText

        anchors.left: parent.left
        anchors.leftMargin: Skein.spaceM
        anchors.verticalCenter: parent.verticalCenter
        text: root.currentLabel
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textBody
      }

      Text {
        anchors.right: parent.right
        anchors.rightMargin: Skein.spaceM
        anchors.verticalCenter: parent.verticalCenter
        text: root.open ? "▴" : "▾"
        color: Skein.muted
        font.family: Skein.fontFamily
        font.pointSize: Skein.textSmall
      }

      MouseArea {
        id: head

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openList()
      }

      FocusRing {
        anchors.margins: -3
        onTriggered: root.openList()
      }
    }
  }
}
