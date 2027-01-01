import QtQuick
import Quickshell
import "Markup.js" as Markup

// Hover tooltip shown below a bar item.
PopupWindow {
  id: root

  required property Item target
  property string text: ""
  property bool shown: false

  anchor.item: target
  anchor.edges: Edges.Bottom
  anchor.gravity: Edges.Bottom
  anchor.margins.top: Skein.spaceXs

  visible: shown && text !== ""
  implicitWidth: body.implicitWidth + 2 * Skein.spaceM
  implicitHeight: body.implicitHeight + 2 * Skein.spaceS
  color: "transparent"

  Rectangle {
    anchors.fill: parent
    color: Skein.background
    radius: Skein.radius
    border.width: 1
    border.color: Skein.line

    Text {
      id: body

      anchors.centerIn: parent
      text: Markup.toHtml(root.text)
      textFormat: Text.RichText
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
    }
  }
}
