import QtQuick

// A clickable list row: leading glyph, label, optional trailing text.
Rectangle {
  id: root

  property string glyph: ""
  property string text: ""
  property string trailing: ""
  property bool highlighted: false
  property bool dimmed: false
  property bool menu: false // no glyph, and the pointer moves the highlight instead of painting its own

  readonly property int glyphWidth: Skein.px(18)

  signal clicked
  signal pointed // the pointer moved over a menu row

  width: parent ? parent.width : 0
  height: Skein.px(32)
  color: highlighted ? Skein.selected : (mouse.containsMouse && !menu ? Skein.hover : "transparent")

  Behavior on color {
    ColorAnimation {
      duration: Skein.fast
      easing.type: Skein.easing
    }
  }
  radius: Skein.radiusInner

  Row {
    anchors.fill: parent
    anchors.leftMargin: Skein.spaceS
    anchors.rightMargin: Skein.spaceS
    spacing: Skein.spaceS

    Text {
      visible: !root.menu
      anchors.verticalCenter: parent.verticalCenter
      width: root.glyphWidth
      text: root.glyph
      color: root.highlighted ? Skein.accent : Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - (root.menu ? 0 : root.glyphWidth + Skein.spaceS) - (trail.visible ? trail.implicitWidth + Skein.spaceS : 0)
      elide: Text.ElideRight
      text: root.text
      textFormat: Text.PlainText
      opacity: root.dimmed ? 0.4 : 1
      color: root.highlighted ? Skein.accent : Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
      font.weight: root.highlighted ? Font.Medium : Font.Normal
    }

    Text {
      id: trail

      visible: root.trailing !== ""
      anchors.verticalCenter: parent.verticalCenter
      text: root.trailing
      color: Skein.muted
      font.family: Skein.fontFamily
      font.pointSize: Skein.textSmall
    }
  }

  MouseArea {
    id: mouse

    anchors.fill: parent
    hoverEnabled: true
    onClicked: root.clicked()
    onPositionChanged: if (root.menu) {
      root.pointed();
    }
  }

  FocusRing {
    usable: !root.menu
    onTriggered: root.clicked()
  }
}
