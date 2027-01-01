import QtQuick

// Label with a checkbox; toggled(bool) fires with the requested state.
SettingsRow {
  id: root

  property bool checked: false
  property bool enabled: true

  signal toggled(bool value)

  dimmed: !enabled

  Rectangle {
    width: Math.round(16 * Skein.textScale)
    height: width
    radius: Skein.radiusInner
    color: root.checked ? Skein.accent : "transparent"
    border.width: 1
    border.color: root.checked ? Skein.accent : Skein.lineStrong

    Text {
      anchors.centerIn: parent
      visible: root.checked
      text: "✓"
      color: Skein.accentText
      font.family: Skein.fontFamily
      font.pointSize: Skein.textSmall
      font.weight: Font.Medium
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggled(!root.checked)
    }

    FocusRing {
      anchors.margins: -3
      usable: root.enabled
      onTriggered: root.toggled(!root.checked)
    }
  }
}
