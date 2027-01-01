import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "Actions.js" as Actions

// The system menu under Skein's logo, with the user's own entries. Log out, restart and shut down ask first.
Panel {
  id: root

  // "group" starts a new group; "ask" and "action" make an entry a question before it runs
  readonly property var entries: builtin.concat(own, session)
  readonly property var actions: Actions.list(Skein.updateCommand)
  readonly property var builtin: actions.filter(entry => entry.menu === "top")
  readonly property var session: actions.filter(entry => entry.menu === "session")

  property var own: [] // from menu-items
  // The most the entries may take before they scroll
  readonly property real room: screen.height - (Skein.barHeight + Skein.barInset + Skein.spaceXs) - Skein.spaceS - 2 * Skein.spaceM
  property int selected: -1 // none, so a stray Enter does nothing
  property var question: null // the entry being asked about
  property int choice: 0 // 0 is Cancel, 1 the action
  property string updateNote: ""

  function run(command: string): void {
    root.open = false;
    Skein.run(command);
  }

  function activate(entry: var): void {
    if (entry.ask) {
      choice = 0;
      question = entry;
    } else {
      run(entry.command);
    }
  }

  function answer(index: int): void {
    if (index === 1) {
      run(question.command);
    } else {
      root.open = false;
    }
  }

  // Search sends Log out, Restart and Shut down here to be asked about
  function takeQuestion(): void {
    const entry = session.find(e => e.id === Skein.menuQuestion);
    if (entry) {
      Skein.menuQuestion = "";
      activate(entry);
    }
  }

  // Scroll so the keyboard selection stays visible
  function reveal(): void {
    const item = rows.itemAt(selected);
    if (!item) {
      return;
    }
    if (item.y < flick.contentY) {
      flick.contentY = item.y;
    } else if (item.y + item.height > flick.contentY + flick.height) {
      flick.contentY = item.y + item.height - flick.height;
    }
  }

  onSelectedChanged: reveal()

  function press(event: var): void {
    const enter = [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key);
    const count = entries.length;
    if (enter && event.isAutoRepeat) {
      event.accepted = true;
      return;
    }
    if (question) {
      if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab].includes(event.key)) {
        choice = 1 - choice;
      } else if (enter) {
        answer(choice);
      } else {
        return;
      }
    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
      selected = (selected + 1) % count;
    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
      selected = selected <= 0 ? count - 1 : selected - 1;
    } else if (event.key === Qt.Key_Home) {
      selected = 0;
    } else if (event.key === Qt.Key_End) {
      selected = count - 1;
    } else if (enter && selected >= 0) {
      activate(entries[selected]);
    } else {
      return;
    }
    event.accepted = true;
  }

  function showUpdates(output: string): void {
    try {
      const state = JSON.parse(output.trim());
      if (state.text !== "") {
        updateNote = `${state.text} update${state.text === "1" ? "" : "s"}`;
      } else if (state.alt === "reboot-required") {
        updateNote = "Restart needed";
      } else if (state.alt === "relaunch-required") {
        updateNote = "Log out needed";
      }
    } catch (e) {
      updateNote = "";
    }
  }

  panelWidth: Math.min(Skein.px(260), screen.width - 2 * Skein.spaceS)
  onOpenChanged: if (!open) {
    // The request to open may have closed a menu that was already open. One on another screen stays closed.
    const focused = Hyprland.focusedMonitor?.name;
    if (Skein.menuQuestion !== "" && (!focused || root.screen.name === focused)) {
      Qt.callLater(() => root.open = true);
    }
  } else {
    selected = -1;
    question = null;
    updateNote = "";
    updateProc.running = true;
    flick.contentY = 0;
    ownFile.reload();
    takeQuestion();
    Qt.callLater(keys.forceActiveFocus);
  }

  FileView {
    id: ownFile

    path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Skein.home}/.config`}/skein/menu-items`
    printErrors: false
    onLoaded: root.own = Actions.own(text())
    onLoadFailed: root.own = []
  }

  Process {
    id: updateProc

    command: [`${Skein.skeinPath}/libexec/waybar/skein-waybar-update`]
    stdout: StdioCollector {
      onStreamFinished: root.showUpdates(text)
    }
  }

  Column {
    id: keys

    width: parent.width
    Keys.onPressed: event => root.press(event)

    Flickable {
      id: flick

      visible: root.question === null
      width: parent.width
      height: Math.min(list.implicitHeight, root.room)
      contentHeight: list.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: list

        width: parent.width

        Repeater {
          id: rows

          model: root.entries

          Column {
            id: entry

            required property var modelData
            required property int index

            width: parent.width

            Item {
              visible: entry.modelData.group === true
              width: parent.width
              height: Skein.spaceS + 1

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 1
                color: Skein.line
              }
            }

            PanelRow {
              menu: true
              text: entry.modelData.text
              trailing: entry.modelData.update ? root.updateNote : (entry.modelData.keys ?? "")
              highlighted: root.selected === entry.index
              onPointed: root.selected = entry.index
              onClicked: root.activate(entry.modelData)
            }
          }
        }
      }
    }

    Column {
      visible: root.question !== null
      width: parent.width
      spacing: Skein.spaceS

      Text {
        width: parent.width
        text: root.question?.ask ?? ""
        wrapMode: Text.Wrap
        color: Skein.foreground
        font.family: Skein.fontFamily
        font.pointSize: Skein.textTitle
        font.weight: Font.Medium
      }

      Text {
        width: parent.width
        text: "Apps that are open will close."
        wrapMode: Text.Wrap
        color: Skein.muted
        font.family: Skein.fontFamily
        font.pointSize: Skein.textBody
      }

      Row {
        anchors.right: parent.right
        spacing: Skein.spaceS

        SmallButton {
          text: "Cancel"
          highlighted: root.choice === 0
          onClicked: root.answer(0)
        }

        SmallButton {
          text: root.question?.action ?? ""
          highlighted: root.choice === 1
          onClicked: root.answer(1)
        }
      }
    }
  }
}
