import QtQuick
import Quickshell.Io

// The pending reminders in the clock panel, with a row to add one.
Column {
  id: root

  property bool open: false // whether the panel that holds the list is open
  property real listRoom: 0 // the most the reminders may take before they scroll
  property bool adding: false
  property int minutes: 10
  property var reminders: []

  // Everything but the reminders themselves
  readonly property real fixedHeight: heading.height + (adding ? form.height + spacing : 0) + 1 + 2 * spacing
  readonly property var choices: [1, 5, 10, 15, 30, 60, 120]
  readonly property string script: `${Skein.skeinPath}/libexec/skein-reminder`

  function reload(): void {
    if (!listProc.running) {
      listProc.running = true;
    }
  }

  function add(): void {
    if (!adding) {
      field.text = "";
      minutes = 10;
      adding = true;
    }
    Qt.callLater(field.forceActiveFocus);
  }

  function dismiss(): void {
    field.focus = false;
    adding = false;
  }

  // Arguments go as a list, so no shell reads the message
  function change(args: var): void {
    if (!changeProc.running) {
      changeProc.command = [script].concat(args);
      changeProc.running = true;
    }
  }

  function set(): void {
    change([`${minutes}`, field.text.trim()]);
    dismiss();
  }

  function step(delta: int): void {
    const i = choices.indexOf(minutes) + delta;
    minutes = choices[Math.max(0, Math.min(choices.length - 1, i))];
  }

  width: parent ? parent.width : 0
  spacing: Skein.spaceS
  onOpenChanged: if (open) {
    reload();
  } else {
    dismiss();
  }

  Process {
    id: listProc

    property string last: ""

    command: [root.script, "json"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text === listProc.last) {
          return;
        }
        listProc.last = text;
        try {
          root.reminders = JSON.parse(text || "[]");
        } catch (e) {
          root.reminders = [];
        }
      }
    }
  }

  Process {
    id: changeProc

    onExited: root.reload()
  }

  // One may fire while the panel is open
  Timer {
    interval: 5000
    running: root.open
    repeat: true
    onTriggered: root.reload()
  }

  Item {
    id: heading

    width: parent.width
    height: Math.max(title.implicitHeight, addButton.height)

    Text {
      id: title

      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: "Reminders"
      color: Skein.foreground
      font.family: Skein.fontFamily
      font.pointSize: Skein.textTitle
      font.weight: Font.Medium
    }

    SmallButton {
      id: addButton

      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: "Add"
      onClicked: root.add()
    }
  }

  Flickable {
    visible: root.reminders.length > 0
    width: parent.width
    // Never less than one reminder, even on a screen too low for it
    height: Math.min(list.implicitHeight, Math.max(Skein.px(32), root.listRoom))
    contentHeight: list.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
      id: list

      width: parent.width
      spacing: Skein.spaceXs

      Repeater {
        model: root.reminders

        Rectangle {
          id: card

          required property var modelData

          width: list.width
          height: Skein.px(32)
          radius: Skein.radiusInner
          color: Skein.card
          border.width: 1
          border.color: Skein.line

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Skein.spaceS
            anchors.right: time.left
            anchors.rightMargin: Skein.spaceS
            anchors.verticalCenter: parent.verticalCenter
            text: card.modelData.message || "Reminder"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Skein.foreground
            font.family: Skein.fontFamily
            font.pointSize: Skein.textBody
          }

          Text {
            id: time

            anchors.right: remove.left
            anchors.rightMargin: Skein.spaceS
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.locale("en_US").toString(new Date(card.modelData.at * 1000), Skein.clock24h ? "HH:mm" : "h:mm AP")
            color: Skein.muted
            font.family: Skein.fontFamily
            font.pointSize: Skein.textSmall
          }

          Text {
            id: remove

            anchors.right: parent.right
            anchors.rightMargin: Skein.spaceS
            anchors.verticalCenter: parent.verticalCenter
            text: "✕"
            color: Skein.muted
            font.pointSize: Skein.textSmall

            MouseArea {
              anchors.fill: parent
              anchors.margins: -6
              onClicked: root.change(["cancel", card.modelData.id])
            }

            FocusRing {
              anchors.margins: -6
              onTriggered: root.change(["cancel", card.modelData.id])
            }
          }
        }
      }
    }
  }

  Column {
    id: form

    visible: root.adding
    width: parent.width
    spacing: Skein.spaceS

    Rectangle {
      width: parent.width
      height: Skein.px(32)
      radius: Skein.radiusInner
      color: Skein.card
      border.width: 1
      border.color: Skein.lineStrong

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
        onAccepted: root.set()

        // Takes Escape from the panel's shortcut, so it closes only this row
        Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
        Keys.onEscapePressed: root.dismiss()
        Keys.onUpPressed: root.step(1)
        Keys.onDownPressed: root.step(-1)

        Text {
          visible: field.text === ""
          anchors.verticalCenter: parent.verticalCenter
          text: "What about?"
          color: Skein.muted
          font: field.font
        }
      }
    }

    Flow {
      width: parent.width
      spacing: Skein.spaceXs

      Repeater {
        model: root.choices

        SmallButton {
          required property int modelData

          text: `${modelData}`
          highlighted: root.minutes === modelData
          onClicked: root.minutes = modelData
        }
      }
    }

    SmallButton {
      anchors.right: parent.right
      text: `Remind in ${root.minutes} min`
      onClicked: root.set()
    }
  }

  Rectangle {
    width: parent.width
    height: 1
    color: Skein.line
  }
}
