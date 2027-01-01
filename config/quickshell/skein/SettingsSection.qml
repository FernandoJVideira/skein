import QtQuick

// A titled card of settings rows separated by hairlines.
Column {
  id: root

  property string title: ""
  default property alias rows: list.data

  width: parent ? parent.width : 0
  spacing: Skein.spaceS

  Text {
    visible: root.title !== ""
    leftPadding: Skein.spaceXs
    topPadding: Skein.spaceS
    text: root.title
    color: Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
    font.weight: Font.Medium
  }

  Rectangle {
    width: parent.width
    // One pixel short and clipped: hides the last row's divider, which would sit on the card's edge
    height: list.implicitHeight - 1
    radius: Skein.radiusInner
    color: Skein.card
    clip: true

    Column {
      id: list

      width: parent.width
    }

    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: 1
      border.color: Skein.line
    }
  }
}
