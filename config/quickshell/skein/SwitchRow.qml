import QtQuick

// Label with a toggle switch; toggled(bool) fires with the requested state, the owner updates `checked`.
SettingsRow {
  id: root

  property bool checked: false
  property bool enabled: true

  signal toggled(bool value)

  dimmed: !enabled

  Rectangle {
    width: Math.round(36 * Skein.textScale)
    height: Math.round(20 * Skein.textScale)
    radius: height / 2
    color: root.checked ? Skein.accent : Skein.track

    Behavior on color {
      ColorAnimation {
        duration: Skein.fast
        easing.type: Skein.easing
      }
    }

    Rectangle {
      width: parent.height - 4
      height: width
      radius: width / 2
      y: 2
      x: root.checked ? parent.width - width - 2 : 2
      color: root.checked ? Skein.accentText : Skein.muted

      Behavior on x {
        NumberAnimation {
          duration: Skein.normal
          easing.type: Skein.easing
        }
      }
    }

    MouseArea {
      anchors.fill: parent
      enabled: root.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggled(!root.checked)
    }
  }
}
