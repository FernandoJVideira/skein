import QtQuick
import Quickshell
import Quickshell.Io

// The system menu under Skein's logo, with the user's own entries. Log out, restart and shut down ask first.
Panel {
  id: root

  // "group" starts a new group; "ask" and "action" make an entry a question before it runs
  readonly property var entries: builtin.concat(own, session)
  readonly property var builtin: [
    {
      text: "About this computer",
      command: "qs -c skein ipc call settings page system"
    },
    {
      text: "Settings…",
      command: "qs -c skein ipc call settings open",
      keys: "Super ,"
    },
    {
      text: "Software update",
      command: Skein.updateCommand,
      update: true
    },
    {
      text: "Keyboard shortcuts",
      command: "skein-exec skein-menu-keybindings",
      keys: "Super K",
      group: true
    },
    {
      text: "Capture…",
      command: "qs -c skein ipc call bar panel capture",
      keys: "Super Ctrl C"
    }
  ]
  readonly property var session: [
    {
      text: "Lock screen",
      command: "skein-exec skein-system-lock",
      keys: "Super Ctrl L",
      group: true
    },
    {
      text: "Sleep",
      // hypridle, which locks before sleep, can be stopped
      command: "skein-exec skein-system-lock && systemctl suspend"
    },
    {
      text: "Log out…",
      command: "skein-exec skein-system-logout",
      ask: "Log out now?",
      action: "Log out"
    },
    {
      text: "Restart…",
      command: "skein-exec skein-system-reboot",
      ask: "Restart now?",
      action: "Restart"
    },
    {
      text: "Shut down…",
      command: "skein-exec skein-system-shutdown",
      ask: "Shut down now?",
      action: "Shut down"
    }
  ]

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

  // "Label<TAB>command" a line
  function readOwn(content: string): void {
    const result = [];
    for (const line of content.split("\n")) {
      const match = line.match(/^\t*([^\t]+)\t+(.*?)\t*$/);
      if (match && match[2] !== "" && !match[1].startsWith("#")) {
        result.push({
          text: match[1],
          command: match[2],
          group: result.length === 0
        });
      }
    }
    own = result;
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
  onOpenChanged: if (open) {
    selected = -1;
    question = null;
    updateNote = "";
    updateProc.running = true;
    flick.contentY = 0;
    ownFile.reload();
    Qt.callLater(keys.forceActiveFocus);
  }

  FileView {
    id: ownFile

    path: `${Quickshell.env("XDG_CONFIG_HOME") || `${Skein.home}/.config`}/skein/menu-items`
    printErrors: false
    onLoaded: root.readOwn(text())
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
