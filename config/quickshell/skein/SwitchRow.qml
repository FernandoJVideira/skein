import QtQuick

// Label with a toggle switch; toggled(bool) fires with the requested state, the owner updates `checked`.
SettingsRow {
  id: root

  property bool checked: false
  property bool enabled: true

  signal toggled(bool value)

  dimmed: !enabled

  Toggle {
    checked: root.checked
    usable: root.enabled
    onToggled: value => root.toggled(value)
  }
}
