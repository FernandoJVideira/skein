import QtQuick

// Label with push buttons on the right. actions: a list of {text, run}.
SettingsRow {
  id: root

  property var actions: []

  Row {
    spacing: Skein.spaceS

    // By index, so that the functions stay in `actions` and are not copied into the model
    Repeater {
      model: root.actions.length

      SmallButton {
        required property int index

        text: root.actions[index].text
        onClicked: root.actions[index].run()
      }
    }
  }
}
