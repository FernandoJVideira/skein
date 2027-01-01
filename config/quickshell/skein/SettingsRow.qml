import QtQuick

// Base of every settings row: a label with an optional description on the left, the control on the right.
Item {
  id: root

  property string label: ""
  property string description: ""
  property bool dimmed: false
  default property alias control: slot.data
  // Something at the far left of the row, such as a drag handle
  property alias leading: leadSlot.data

  width: parent ? parent.width : 0
  implicitHeight: Math.max(Math.round(48 * Skein.textScale), texts.implicitHeight + 2 * Skein.spaceL, slot.height + 2 * Skein.spaceL)
  height: implicitHeight
  opacity: dimmed ? 0.4 : 1

  Column {
    id: texts

    anchors.left: leadSlot.right
    anchors.leftMargin: leadSlot.width > 0 ? Skein.spaceS : 0
    anchors.right: slot.left
    anchors.rightMargin: Skein.spaceM
    anchors.verticalCenter: parent.verticalCenter
    spacing: Skein.spaceXs

    Text {
      width: parent.width
      elide: Text.ElideRight
      text: root.label
      textFormat: Text.PlainText
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
    }

    Text {
      visible: root.description !== ""
      width: parent.width
      wrapMode: Text.WordWrap
      text: root.description
      textFormat: Text.PlainText
      color: Skein.muted
      font.family: Skein.fontFamily
      font.pointSize: Skein.textSmall
    }
  }

  Rectangle {
    anchors.left: parent.left
    anchors.leftMargin: Skein.spaceM
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 1
    color: Skein.line
  }

  Item {
    id: leadSlot

    anchors.left: parent.left
    anchors.leftMargin: Skein.spaceM
    anchors.verticalCenter: parent.verticalCenter
    width: childrenRect.width
    height: childrenRect.height
  }

  Item {
    id: slot

    anchors.right: parent.right
    anchors.rightMargin: Skein.spaceM
    anchors.verticalCenter: parent.verticalCenter
    width: childrenRect.width
    height: childrenRect.height
  }
}
