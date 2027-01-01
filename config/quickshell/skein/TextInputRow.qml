import QtQuick

// Label with a single-line text field. accepted(text) fires on Enter.
SettingsRow {
  id: root

  property alias text: field.text
  property string placeholder: ""

  signal accepted(string text)

  Rectangle {
    width: Math.round(240 * Skein.textScale)
    height: Math.round(26 * Skein.textScale)
    radius: Skein.radiusInner
    color: Skein.card
    border.width: 1
    border.color: field.activeFocus ? Skein.accent : Skein.lineStrong

    TextInput {
      id: field

      activeFocusOnTab: true
      anchors.fill: parent
      anchors.leftMargin: Skein.spaceS
      anchors.rightMargin: Skein.spaceS
      verticalAlignment: TextInput.AlignVCenter
      clip: true
      color: Skein.foreground
      selectionColor: Skein.accent
      selectedTextColor: Skein.accentText
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
      onAccepted: root.accepted(text)

      Text {
        visible: field.text === "" && !field.activeFocus
        anchors.verticalCenter: parent.verticalCenter
        text: root.placeholder
        color: Skein.muted
        font: field.font
      }
    }
  }
}
