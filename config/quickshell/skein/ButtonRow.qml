import QtQuick

// Label with a push button on the right.
SettingsRow {
  id: root

  property string buttonText: ""
  property bool enabled: true

  signal clicked

  dimmed: !enabled

  SmallButton {
    text: root.buttonText
    enabled: root.enabled
    // The row already dims
    opacity: 1
    onClicked: root.clicked()
  }
}
