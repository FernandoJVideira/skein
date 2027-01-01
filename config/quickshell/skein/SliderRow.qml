import QtQuick

// Label with a value readout and a 0..maximum slider underneath; moved(v) fires while dragging.
Item {
  id: root

  property string label: ""
  property string valueText: ""
  property real value: 0
  property real maximum: 1

  signal moved(real value)

  width: parent ? parent.width : 0
  height: Math.round(70 * Skein.textScale)

  // hairline under the row, like the other settings rows
  Rectangle {
    anchors.left: parent.left
    anchors.leftMargin: Skein.spaceM
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 1
    color: Skein.line
  }

  Text {
    anchors.left: parent.left
    anchors.leftMargin: Skein.spaceM
    anchors.top: parent.top
    anchors.topMargin: Skein.spaceM
    text: root.label
    color: Skein.foreground
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
  }

  Text {
    anchors.right: parent.right
    anchors.rightMargin: Skein.spaceM
    anchors.top: parent.top
    anchors.topMargin: Skein.spaceM
    text: root.valueText
    color: Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textSmall
  }

  PanelSlider {
    anchors.left: parent.left
    anchors.leftMargin: Skein.spaceM
    anchors.right: parent.right
    anchors.rightMargin: Skein.spaceM
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Skein.spaceM
    value: root.value
    maximum: root.maximum
    onMoved: v => root.moved(v)
  }
}
