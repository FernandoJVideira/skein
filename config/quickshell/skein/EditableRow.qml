import QtQuick

// A label with its current value and a pencil button. The pencil opens a text field with Save and Cancel
// (Enter saves, Escape cancels); accepted(text) fires with the new value.
SettingsRow {
  id: root

  property string value: ""
  property string placeholder: ""
  property bool editing: false

  signal accepted(string text)

  // A hidden field must not keep the keyboard: the pencil takes it back
  onEditingChanged: if (!editing && field.activeFocus) {
    field.nextItemInFocusChain(false).forceActiveFocus(Qt.TabFocusReason);
  }

  function startEditing(): void {
    field.text = value;
    editing = true;
    field.forceActiveFocus();
    field.selectAll();
  }

  function save(): void {
    const text = field.text.trim();
    editing = false;
    if (text !== "" && text !== value) {
      accepted(text);
    }
  }

  Row {
    spacing: Skein.spaceS

    // Reading: the value and a pencil
    Text {
      visible: !root.editing
      anchors.verticalCenter: parent.verticalCenter
      text: root.value
      color: Skein.muted
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
    }

    SmallButton {
      visible: !root.editing
      text: Skein.glyph(0xf03eb)
      onClicked: root.startEditing()
    }

    // Editing: a text field, Save and Cancel
    Rectangle {
      visible: root.editing
      anchors.verticalCenter: parent.verticalCenter
      width: Math.round(200 * Skein.textScale)
      height: Math.round(26 * Skein.textScale)
      radius: Skein.radiusInner
      color: Skein.card
      border.width: 1
      border.color: Skein.accent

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
        onAccepted: root.save()
        Keys.onEscapePressed: root.editing = false

        Text {
          visible: field.text === ""
          anchors.verticalCenter: parent.verticalCenter
          text: root.placeholder
          color: Skein.muted
          font: field.font
        }
      }
    }

    SmallButton {
      visible: root.editing
      text: "Save"
      highlighted: true
      onClicked: root.save()
    }

    SmallButton {
      visible: root.editing
      text: "Cancel"
      onClicked: root.editing = false
    }
  }
}
