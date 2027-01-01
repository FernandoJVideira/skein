import QtQuick

// A small rounded button for rows of controls.
Rectangle {
  id: button

  property string text: ""
  property bool enabled: true
  property bool highlighted: false

  signal clicked

  width: Math.max(Math.round(30 * Skein.textScale), label.implicitWidth + 2 * Skein.spaceM)
  height: Math.round(26 * Skein.textScale)
  radius: Skein.radiusInner
  opacity: enabled ? 1 : 0.4
  color: highlighted ? Skein.accent : (area.containsMouse && enabled ? Skein.hover : Skein.card)

  Behavior on color {
    ColorAnimation {
      duration: Skein.fast
      easing.type: Skein.easing
    }
  }
  border.width: 1
  border.color: highlighted ? Skein.accent : Skein.line

  Text {
    id: label

    anchors.centerIn: parent
    text: button.text
    color: button.highlighted ? Skein.accentText : Skein.foreground
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
  }

  MouseArea {
    id: area

    anchors.fill: parent
    hoverEnabled: true
    enabled: button.enabled
    cursorShape: Qt.PointingHandCursor
    onClicked: button.clicked()
  }

  FocusRing {
    anchors.margins: -3
    usable: button.enabled
    onTriggered: button.clicked()
  }
}
