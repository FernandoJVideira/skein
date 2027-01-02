import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Dock: turn the dock on, how it looks and behaves, and which apps it holds.
SettingsPage {
  id: root

  // Icon packs: what is installed or can be downloaded, and the one in use
  property var packs: []
  property bool busy: false
  property string busyText: ""
  readonly property string packTool: `${Skein.skeinPath}/libexec/skein-icon-pack`

  function loadPacks(): void {
    if (!listProc.running) {
      listProc.running = true;
    }
  }

  // Run one command of the pack tool; the list is read again when it ends
  function runPack(text: string, script: string, id: string): void {
    if (busy) {
      return;
    }
    busy = true;
    busyText = text;
    toolProc.command = ["bash", "-c", script, "_", packTool, id];
    toolProc.running = true;
  }

  Component.onCompleted: loadPacks()

  // The rarer settings, folded away until asked for
  property bool more: false

  // Settings search asks for this when the row it wants is not in sight
  function unfold(): void {
    more = true;
  }

  // The app search below the list
  property bool adding: false

  // --- dragging an app to another place ---
  property string dragId: ""
  property real dragY: 0 // pointer, in scene coordinates
  property int dropIndex: 0 // among the other apps
  property real scrollSpeed: 0

  // No scrolling by hand while a row is being dragged
  interactive: dragId === ""

  function dragMoved(y: real): void {
    dragY = y;
    let above = 0;
    for (let i = 0; i < appRows.count; i++) {
      const row = appRows.itemAt(i);
      if (row && row.modelData !== dragId && row.mapToItem(null, 0, row.height / 2).y < y) {
        above++;
      }
    }
    dropIndex = above;
    const top = root.mapToItem(null, 0, 0).y;
    scrollSpeed = y < top + 50 ? -8 : (y > top + height - 50 ? 8 : 0);
  }

  function finishDrag(drop: bool): void {
    const id = dragId;
    dragId = "";
    scrollSpeed = 0;
    if (drop && id !== "") {
      DockConfig.place(id, dropIndex);
    }
  }

  Timer {
    interval: 16
    repeat: true
    running: root.scrollSpeed !== 0
    onTriggered: {
      root.contentY = Math.max(0, Math.min(root.contentHeight - root.height, root.contentY + root.scrollSpeed));
      root.dragMoved(root.dragY);
    }
  }

  Process {
    id: listProc

    command: [root.packTool, "list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.packs = JSON.parse(text);
        } catch (e) {
          // keep the last list
        }
      }
    }
  }

  Process {
    id: toolProc

    onExited: {
      root.busy = false;
      root.loadPacks();
    }
  }

  // Ready-made docks: position, size and behavior in one click. The apps you keep stay as they are.
  readonly property var presets: [
    {
      name: "Classic",
      description: "Always at the bottom",
      settings: {
        position: "bottom",
        iconSize: 48,
        magnify: true,
        magnifySize: 72,
        autoHide: false,
        showRunning: true,
        showIndicators: true,
        showTrash: true,
        showDownloads: true
      }
    },
    {
      name: "Hidden",
      description: "Appears at the edge",
      settings: {
        position: "bottom",
        iconSize: 44,
        magnify: true,
        magnifySize: 64,
        autoHide: true,
        showRunning: true,
        showIndicators: true,
        showTrash: false,
        showDownloads: false
      }
    },
    {
      name: "Side",
      description: "A strip on the left",
      settings: {
        position: "left",
        iconSize: 40,
        magnify: false,
        magnifySize: 40,
        autoHide: false,
        showRunning: true,
        showIndicators: true,
        showTrash: false,
        showDownloads: false
      }
    }
  ]

  function presetActive(preset: var): bool {
    return Object.keys(preset.settings).every(key => DockConfig[key] === preset.settings[key]);
  }

  readonly property string search: searchRow.text.trim().toLowerCase()
  // Installed apps that are not in the dock yet, filtered by the search box
  readonly property var available: DesktopEntries.applications.values.filter(e => !e.noDisplay && !DockConfig.pinned.includes(e.id) && (search === "" || e.name.toLowerCase().includes(search))).sort((a, b) => a.name.localeCompare(b.name)).slice(0, 8)

  SettingsSection {
    SwitchRow {
      label: "Show dock"
      description: "Your apps in a row at the edge of the screen"
      checked: DockConfig.enabled
      onToggled: value => DockConfig.set("enabled", value)
    }
  }

  Column {
    visible: DockConfig.enabled
    width: parent.width
    spacing: Skein.spaceL

    Row {
      width: parent.width
      spacing: Skein.spaceM

      Repeater {
        model: root.presets

        Rectangle {
          id: card

          required property var modelData
          readonly property bool active: root.presetActive(modelData)

          width: (parent.width - 2 * Skein.spaceM) / 3
          height: cardColumn.implicitHeight + 2 * Skein.spaceS
          radius: Skein.radiusInner
          color: cardArea.containsMouse ? Skein.hover : Skein.card
          border.width: 1
          border.color: active ? Skein.foreground : Skein.line

          Column {
            id: cardColumn

            x: Skein.spaceS
            y: Skein.spaceS
            width: parent.width - 2 * Skein.spaceS
            spacing: Skein.spaceXs

            DockPreview {
              width: parent.width
              settings: card.modelData.settings
            }

            Text {
              width: parent.width
              elide: Text.ElideRight
              text: card.modelData.name
              color: Skein.foreground
              font.family: Skein.fontFamily
              font.pointSize: Skein.textBody
            }

            Text {
              width: parent.width
              wrapMode: Text.WordWrap
              text: card.modelData.description
              color: Skein.muted
              font.family: Skein.fontFamily
              font.pointSize: Skein.textSmall
            }
          }

          MouseArea {
            id: cardArea

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: DockConfig.applyLayout(card.modelData.settings)
          }

          FocusRing {
            anchors.margins: -3
            onTriggered: DockConfig.applyLayout(card.modelData.settings)
          }
        }
      }
    }

    SettingsSection {
      ComboRow {
        label: "Position"
        options: [
          {
            label: "Bottom",
            value: "bottom"
          },
          {
            label: "Left",
            value: "left"
          },
          {
            label: "Right",
            value: "right"
          }
        ]
        current: DockConfig.position
        onChosen: value => DockConfig.set("position", value)
      }

      SliderRow {
        label: "Size"
        valueText: `${DockConfig.iconSize} px`
        value: (DockConfig.iconSize - 28) / 84
        onMoved: v => DockConfig.set("iconSize", Math.round(28 + v * 84))
      }

      SwitchRow {
        label: "Icons grow under the pointer"
        checked: DockConfig.magnify
        onToggled: value => DockConfig.set("magnify", value)
      }

      SwitchRow {
        label: "Hide until you reach the edge"
        checked: DockConfig.autoHide
        onToggled: value => DockConfig.set("autoHide", value)
      }
    }

    SettingsSection {
      title: "Apps"

      SettingsRow {
        visible: DockConfig.pinned.length === 0
        label: "Nothing kept in the dock yet"
        description: "Add apps below, or right-click an open app in the dock and choose Keep in Dock"
      }

      Repeater {
        id: appRows

        // ScriptModel moves a row instead of rebuilding it, so it keeps the keyboard
        model: ScriptModel {
          values: DockConfig.pinned
        }

        Item {
          id: pinnedRow

          required property string modelData
          required property int index

          // The key the dock stores your own icon under: the lowercase desktop id
          readonly property var entry: DesktopEntries.byId(modelData) ?? DesktopEntries.heuristicLookup(modelData)
          readonly property string appKey: (entry?.id ?? modelData).toLowerCase().replace(/\.desktop$/, "")
          // Its place among the apps that are not being dragged
          readonly property int place: DockConfig.pinned.filter(id => id !== root.dragId).indexOf(modelData)
          readonly property bool target: root.dragId !== "" && root.dragId !== modelData
          property bool open: false

          signal chosen(string value)

          function openMenu(): void {
            const options = [];
            if (index > 0) {
              options.push({
                label: "Move up",
                value: "up"
              });
            }
            if (index < DockConfig.pinned.length - 1) {
              options.push({
                label: "Move down",
                value: "down"
              });
            }
            options.push({
              label: "Icon…",
              value: "icon"
            });
            if ((DockConfig.icons[appKey] ?? "") !== "") {
              options.push({
                label: "Reset icon",
                value: "reset"
              });
            }
            options.push({
              label: "Remove",
              value: "remove"
            });
            if (modelData.startsWith("skein-custom-")) {
              options.push({
                label: "Delete",
                value: "delete"
              });
            }
            open = true;
            Skein.dropdownRequested(pinnedRow, menuButton, options, "");
          }

          onChosen: value => {
            if (value === "up" || value === "down") {
              DockConfig.move(modelData, value === "up" ? -1 : 1);
            } else if (value === "icon") {
              root.backend.external([`${DockConfig.script}`, "choose-icon", appKey], true);
            } else if (value === "reset") {
              DockConfig.resetIcon(appKey);
            } else if (value === "remove") {
              DockConfig.unpin(modelData);
            } else if (value === "delete") {
              DockConfig.removeLauncher(modelData);
            }
          }

          width: parent.width
          height: appRow.height

          AppRow {
            id: appRow

            x: Skein.spaceL
            width: parent.width - x
            opacity: root.dragId === pinnedRow.modelData ? 0.35 : 1
            entry: pinnedRow.entry
            fallbackName: pinnedRow.modelData

            SmallButton {
              id: menuButton

              text: "⋯"
              onClicked: pinnedRow.openMenu()
            }
          }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Skein.spaceM
            anchors.verticalCenter: parent.verticalCenter
            text: "⠿"
            color: handle.containsMouse || root.dragId === pinnedRow.modelData ? Skein.foreground : Skein.muted
            font.pointSize: Skein.textTitle

            MouseArea {
              id: handle

              anchors.fill: parent
              anchors.margins: -6
              hoverEnabled: true
              // The page scrolls vertically too: keep the drag from being taken over by it
              preventStealing: true
              cursorShape: Qt.SizeVerCursor
              onPressed: mouse => {
                root.dragId = pinnedRow.modelData;
                root.dragMoved(mapToItem(null, mouse.x, mouse.y).y);
              }
              onPositionChanged: mouse => root.dragMoved(mapToItem(null, mouse.x, mouse.y).y)
              onReleased: root.finishDrag(true)
              onCanceled: root.finishDrag(false)
            }
          }

          // Where the dragged app will land: above this row, or under the last one
          Rectangle {
            visible: pinnedRow.target && (pinnedRow.place === root.dropIndex || (root.dropIndex === DockConfig.pinned.length - 1 && pinnedRow.place === root.dropIndex - 1))
            y: pinnedRow.place === root.dropIndex ? 0 : parent.height - height
            width: parent.width
            height: 2
            color: Skein.foreground
          }
        }
      }

      ButtonRow {
        visible: !root.adding
        label: "Add an app…"
        buttonText: "Search"
        onClicked: {
          root.adding = true;
          Qt.callLater(() => searchRow.nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason));
        }
      }

      TextInputRow {
        id: searchRow

        visible: root.adding
        label: "Add an app…"
        placeholder: "Search installed apps"
      }

      Repeater {
        model: root.adding ? root.available : []

        AppRow {
          id: availableRow

          required property var modelData

          entry: modelData

          SmallButton {
            text: "Add"
            onClicked: DockConfig.pin(availableRow.modelData.id)
          }
        }
      }

      SettingsRow {
        visible: root.adding && root.available.length === 0
        label: root.search === "" ? "Every app is already in the dock" : "No app matches"
      }
    }

    SettingsSection {
      ButtonRow {
        label: "More"
        description: "Open apps, Downloads and Trash, icon packs, your own launcher"
        buttonText: root.more ? "▾" : "›"
        onClicked: root.more = !root.more
      }

      SliderRow {
        visible: root.more && DockConfig.magnify
        label: "Magnified size"
        valueText: `${DockConfig.magnifySize} px`
        value: (DockConfig.magnifySize - 40) / 120
        onMoved: v => DockConfig.set("magnifySize", Math.max(DockConfig.iconSize, Math.round(40 + v * 120)))
      }

      SwitchRow {
        visible: root.more
        label: "Show open apps"
        description: "Apps that are open but not kept in the dock appear after a divider"
        checked: DockConfig.showRunning
        onToggled: value => DockConfig.set("showRunning", value)
      }

      SwitchRow {
        visible: root.more
        label: "Line under open apps"
        checked: DockConfig.showIndicators
        onToggled: value => DockConfig.set("showIndicators", value)
      }

      SwitchRow {
        visible: root.more
        label: "Downloads folder"
        description: "A shortcut to your Downloads folder at the end of the dock"
        checked: DockConfig.showDownloads
        onToggled: value => DockConfig.set("showDownloads", value)
      }

      SwitchRow {
        visible: root.more
        label: "Trash"
        description: "Open the trash, or empty it from the right-click menu"
        checked: DockConfig.showTrash
        onToggled: value => DockConfig.set("showTrash", value)
      }
    }

    SettingsSection {
      visible: root.more
      title: "Icon pack"

      SettingsRow {
        visible: root.busy
        label: root.busyText
        description: "Hang on, this can take a minute. You can keep using the system meanwhile."
      }

      Repeater {
        model: root.packs

        SettingsRow {
          id: packRow

          required property var modelData

          dimmed: root.busy
          label: modelData.active ? `${modelData.name} (in use)` : modelData.name
          description: modelData.kind === "system" && !modelData.installed ? "Not installed on this system" : modelData.description

          // A taste of the pack: a few well known apps drawn with it
          leading: Row {
            spacing: 6

            Repeater {
              model: packRow.modelData.preview ?? []

              Image {
                required property string modelData

                width: Math.round(30 * Skein.textScale)
                height: width
                source: `file://${modelData}`
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
              }
            }
          }

          Row {
            spacing: 6

            SmallButton {
              visible: !packRow.modelData.installed && packRow.modelData.kind === "git"
              enabled: !root.busy
              text: "Download and apply"
              onClicked: root.runPack(`Downloading ${packRow.modelData.name}…`, '"$1" install "$2" && "$1" apply "$2"; true', packRow.modelData.id)
            }

            SmallButton {
              visible: packRow.modelData.installed && !packRow.modelData.active
              enabled: !root.busy
              text: "Apply"
              onClicked: root.runPack("Applying…", '"$1" apply "$2"', packRow.modelData.id)
            }

            SmallButton {
              visible: packRow.modelData.installed && packRow.modelData.active
              enabled: false
              highlighted: true
              text: "In use"
            }

            SmallButton {
              visible: packRow.modelData.installed && packRow.modelData.removable
              enabled: !root.busy
              text: "Remove"
              onClicked: root.runPack("Removing…", '"$1" remove "$2"', packRow.modelData.id)
            }
          }
        }
      }

      TextInputRow {
        label: "Add a pack from a link"
        placeholder: "https://… .zip or .tar.xz"
        onAccepted: link => {
          const url = link.trim();
          if (url !== "") {
            root.runPack("Downloading the icon pack…", 'tool="$1"; name="$("$tool" add-url "$2")" && "$tool" apply "$name"; true'.replace("$2", url.replace(/[^A-Za-z0-9:\/._~?&=%+#@,-]/g, "")), "");
          }
        }
      }

      SettingsRow {
        label: "Your own icon for one app"
        description: "Choose Icon… in the ⋯ menu of an app. It always wins over the pack."
      }
    }

    SettingsSection {
      visible: root.more
      title: "Custom launcher"

      TextInputRow {
        id: launcherName

        label: "Name"
        description: "Your own dock entry: a button that runs any command"
        placeholder: "Notes"
      }

      TextInputRow {
        id: launcherCommand

        label: "Command"
        placeholder: "kitty -e nvim ~/notes.md"
      }

      TextInputRow {
        id: launcherIcon

        label: "Icon"
        description: "An image path or an icon name; empty gives a generic icon, and Icon… on the app changes it later"
        placeholder: "~/Pictures/notes.png"
      }

      ButtonRow {
        label: "Add to the dock"
        description: "It is also a normal app entry: the launcher finds it, and the list of apps can reorder or remove it"
        buttonText: "Add"
        enabled: launcherName.text.trim() !== "" && launcherCommand.text.trim() !== ""
        onClicked: {
          DockConfig.addLauncher(launcherName.text.trim(), launcherCommand.text.trim(), launcherIcon.text.trim());
          launcherName.text = "";
          launcherCommand.text = "";
          launcherIcon.text = "";
        }
      }
    }
  }
}
