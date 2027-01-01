import QtQuick

// Settings > Menu Bar: what the bar shows and where, and how it looks.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})

  // No scrolling by hand while a row is being dragged
  interactive: dragId === ""
  readonly property var sections: [
    {
      key: "left",
      label: "Left"
    },
    {
      key: "center",
      label: "Center"
    },
    {
      key: "right",
      label: "Right"
    }
  ]

  // Items in no section: hidden from the bar
  readonly property var hidden: Skein.barItems.filter(item => Skein.sectionOf(item.id) === "" && (item.id !== "agents" || Skein.ai))

  // --- dragging rows of the side lists ---
  property string dragId: ""
  property real dragY: 0 // pointer, in scene coordinates
  property var dropTarget: null // {section, before, lineY}
  property real scrollSpeed: 0

  function boxes(): var {
    const result = [];
    for (let i = 0; i < sectionRepeater.count; i++) {
      result.push(sectionRepeater.itemAt(i));
    }
    return result;
  }

  // Where the dragged row would land for a pointer at scene y
  function computeTarget(y: real): var {
    const all = boxes();
    let best = all[0];
    let bestDistance = Infinity;
    for (const box of all) {
      const top = box.mapToItem(null, 0, 0).y;
      const distance = y < top ? top - y : (y > top + box.height ? y - top - box.height : 0);
      if (distance < bestDistance) {
        best = box;
        bestDistance = distance;
      }
    }
    const key = best.modelData.key;
    const ids = Skein.barLayout[key].filter(id => id !== dragId);
    let before = "";
    let lineScene = 0;
    const cells = best.rowItems;
    for (let i = 0; i < cells.count; i++) {
      const cell = cells.itemAt(i);
      if (!cell || cell.modelData === dragId) {
        continue;
      }
      const top = cell.mapToItem(null, 0, 0).y;
      if (y < top + cell.height / 2) {
        before = cell.modelData;
        lineScene = top;
        break;
      }
      lineScene = top + cell.height;
    }
    if (ids.length === 0) {
      lineScene = best.mapToItem(null, 0, 0).y + 40;
    }
    const line = contentItem.mapFromItem(null, 0, lineScene);
    return {
      section: key,
      before: before,
      lineY: line.y,
      boxX: contentItem.mapFromItem(null, best.mapToItem(null, 0, 0).x, 0).x,
      boxWidth: best.width
    };
  }

  function dragMoved(y: real): void {
    dragY = y;
    dropTarget = computeTarget(y);
    const top = root.mapToItem(null, 0, 0).y;
    scrollSpeed = y < top + 50 ? -8 : (y > top + height - 50 ? 8 : 0);
  }

  function dragDropped(): void {
    const id = dragId;
    const target = dropTarget;
    dragId = "";
    dropTarget = null;
    scrollSpeed = 0;
    if (id === "" || !target) {
      return;
    }
    const layout = Skein.normalizeLayout(Skein.barLayout);
    for (const s of ["left", "center", "right"]) {
      layout[s] = layout[s].filter(i => i !== id);
    }
    const list = layout[target.section];
    const at = target.before === "" ? list.length : list.indexOf(target.before);
    list.splice(at < 0 ? list.length : at, 0, id);
    Skein.saveLayout(layout);
  }

  Timer {
    interval: 16
    repeat: true
    running: root.scrollSpeed !== 0
    onTriggered: root.contentY = Math.max(0, Math.min(root.contentHeight - root.height, root.contentY + root.scrollSpeed))
  }

  // The row being dragged, following the pointer
  Rectangle {
    visible: root.dragId !== ""
    z: 100
    width: Math.min(root.width - 2 * Skein.spaceM, 360)
    height: Math.round(36 * Skein.textScale)
    x: Skein.spaceM
    y: root.contentItem.mapFromItem(null, 0, root.dragY).y - height / 2
    radius: Skein.radiusInner
    color: Skein.accent

    Text {
      anchors.left: parent.left
      anchors.leftMargin: Skein.spaceM
      anchors.verticalCenter: parent.verticalCenter
      text: root.item(root.dragId)?.label ?? ""
      color: Skein.accentText
      font.family: Skein.fontFamily
      font.pointSize: Skein.textBody
      font.weight: Font.Medium
    }
  }

  // Where it will land
  Rectangle {
    visible: root.dragId !== "" && root.dropTarget !== null
    z: 99
    x: (root.dropTarget?.boxX ?? 0) + 6
    y: (root.dropTarget?.lineY ?? 0) - 1
    width: (root.dropTarget?.boxWidth ?? 0) - 12
    height: 3
    radius: height / 2
    color: Skein.accent
  }

  function item(id: string): var {
    return Skein.barItems.find(i => i.id === id);
  }

  SettingsSection {
    title: "Look"

    SliderRow {
      label: "Height"
      valueText: `${Skein.barSize} px`
      value: (Skein.barSize - 20) / 28
      onMoved: v => Skein.setBar("barSize", Math.round(20 + v * 28))
    }

    SliderRow {
      label: "Transparency"
      valueText: `${Math.round((1 - Skein.barOpacity) * 100)}%`
      value: (1 - Skein.barOpacity) / 0.7
      onMoved: v => Skein.setBar("barOpacity", Math.round((1 - v * 0.7) * 100) / 100)
    }

    SwitchRow {
      label: "Floating bar"
      description: "Rounded, with a gap around it"
      checked: Skein.barFloating
      onToggled: value => Skein.setBar("barFloating", value)
    }

    SwitchRow {
      label: "Outline"
      description: "A thin accent line around the bar"
      checked: Skein.barBorder
      onToggled: value => Skein.setBar("barBorder", value)
    }

    ComboRow {
      label: "Style"
      description: "Pills puts each side of the bar in its own rounded capsule"
      options: [
        {
          label: "Classic",
          value: "classic"
        },
        {
          label: "Pills",
          value: "pills"
        }
      ]
      current: Skein.barStyle
      onChosen: value => Skein.setBar("barStyle", value)
    }

    ComboRow {
      label: "Spacing"
      options: [
        {
          label: "Compact",
          value: "compact"
        },
        {
          label: "Default",
          value: "default"
        },
        {
          label: "Comfortable",
          value: "comfortable"
        }
      ]
      current: Skein.barDensity
      onChosen: value => Skein.setBar("barDensity", value)
    }

    SwitchRow {
      label: "Mode indicators"
      description: "Recording, night light, reminders and do not disturb, beside the tray arrow"
      checked: Skein.showModes
      onToggled: value => Skein.setBar("showModes", value)
    }
  }

  SettingsSection {
    title: "Clock"

    ComboRow {
      label: "Format"
      options: [
        {
          label: "Weekday and time",
          value: "day"
        },
        {
          label: "Date and time",
          value: "date"
        },
        {
          label: "Time only",
          value: "time"
        }
      ]
      current: Skein.clockStyle
      onChosen: value => Skein.setBar("clockStyle", value)
    }

    SwitchRow {
      label: "24-hour time"
      checked: Skein.clock24h
      onToggled: value => Skein.setBar("clock24h", value)
    }

    SwitchRow {
      label: "Show seconds"
      checked: Skein.clockSeconds
      onToggled: value => Skein.setBar("clockSeconds", value)
    }
  }

  SettingsSection {
    title: "Rearrange"

    ButtonRow {
      label: "Rearrange items on the bar"
      description: "Drag items to another place or side; click Done on the bar when finished"
      buttonText: "Start"
      onClicked: {
        root.backend.close();
        Skein.barEditing = true;
      }
    }
  }

  // One list per side of the bar: move items along it, to another side, or hide them
  Repeater {
    id: sectionRepeater

    model: root.sections

    SettingsSection {
      id: sectionBox

      required property var modelData
      property alias rowItems: rowRepeater

      title: `${modelData.label} side of the bar`

      SettingsRow {
        visible: Skein.barLayout[sectionBox.modelData.key].length === 0
        label: "Empty"
        description: "Add items from the list at the bottom"
      }

      Repeater {
        id: rowRepeater

        model: Skein.barLayout[sectionBox.modelData.key]

        SettingsRow {
          id: itemRow

          required property string modelData
          required property int index

          readonly property var info: root.item(modelData)

          // Keeps its place for when AI is turned on again
          visible: modelData !== "agents" || Skein.ai
          label: info?.label ?? modelData
          opacity: root.dragId === modelData ? 0.35 : 1

          leading: Text {
            text: "⠿"
            color: handle.containsMouse || root.dragId === itemRow.modelData ? Skein.foreground : Skein.muted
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
                root.dragId = itemRow.modelData;
                root.dragMoved(mapToItem(null, mouse.x, mouse.y).y);
              }
              onPositionChanged: mouse => root.dragMoved(mapToItem(null, mouse.x, mouse.y).y)
              onReleased: root.dragDropped()
              onCanceled: root.dragDropped()
            }
          }

          Row {
            spacing: 6

            SmallButton {
              text: "◀"
              enabled: itemRow.index > 0
              onClicked: Skein.moveBarItem(itemRow.modelData, -1)
            }

            SmallButton {
              text: "▶"
              enabled: itemRow.index < Skein.barLayout[sectionBox.modelData.key].length - 1
              onClicked: Skein.moveBarItem(itemRow.modelData, 1)
            }

            Repeater {
              model: root.sections

              SmallButton {
                required property var modelData

                text: modelData.label.charAt(0)
                highlighted: modelData.key === sectionBox.modelData.key
                onClicked: Skein.placeBarItem(itemRow.modelData, modelData.key)
              }
            }

            SmallButton {
              text: "Hide"
              onClicked: Skein.placeBarItem(itemRow.modelData, "")
            }
          }
        }
      }
    }
  }

  SettingsSection {
    title: "Hidden items"
    visible: root.hidden.length > 0

    Repeater {
      model: root.hidden

      SettingsRow {
        id: hiddenRow

        required property var modelData

        label: modelData.label

        Row {
          spacing: 6

          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: "Add to"
            color: Skein.muted
            font.family: Skein.fontFamily
            font.pointSize: Skein.textSmall
          }

          Repeater {
            model: root.sections

            SmallButton {
              required property var modelData

              text: modelData.label
              onClicked: Skein.placeBarItem(hiddenRow.modelData.id, modelData.key)
            }
          }
        }
      }
    }
  }

  SettingsSection {
    title: "Weather"

    SwitchRow {
      label: "Fetch the weather"
      description: "Needed by the weather item; turning it off also stops the background check"
      checked: root.sys.weather ?? true
      onToggled: value => root.backend.set("weather", value, "skein-toggle-weather-check")
    }
  }

  SettingsSection {
    title: "Custom items"

    Repeater {
      model: Skein.customItems

      ButtonRow {
        required property var modelData

        label: `${modelData.icon ?? ""} ${modelData.label || modelData.id}`
        description: modelData.script ? `Runs ${modelData.script}` : (modelData.onClick ? `Click runs ${modelData.onClick}` : "")
        buttonText: "Remove"
        onClicked: Skein.customItemCommand(["remove", modelData.id])
      }
    }

    TextInputRow {
      id: customName

      label: "Name"
      description: "Add your own item to the bar; it appears at the end of the right side, move it in the lists above"
      placeholder: "VPN"
    }

    TextInputRow {
      id: customIcon

      label: "Icon"
      description: "A glyph or a few characters"
      placeholder: "󰖂"
    }

    TextInputRow {
      id: customScript

      label: "Status command"
      description: "Optional. Its output is shown next to the icon (plain text or Waybar-style JSON)"
      placeholder: "~/bin/vpn-status"
    }

    TextInputRow {
      id: customInterval

      label: "Refresh every (seconds)"
      description: "How often the status command runs; empty runs it once"
      placeholder: "10"
    }

    TextInputRow {
      id: customClick

      label: "On click"
      description: "Optional command run when the item is clicked"
      placeholder: "nm-connection-editor"
    }

    ButtonRow {
      label: "Add the item"
      description: "Needs a name and an icon or a status command"
      buttonText: "Add"
      enabled: customName.text.trim() !== "" && (customIcon.text.trim() !== "" || customScript.text.trim() !== "")
      onClicked: {
        const label = customName.text.trim();
        const id = label.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "item";
        const interval = parseInt(customInterval.text);
        Skein.customItemCommand(["add", JSON.stringify({
            id: id,
            label: label,
            icon: customIcon.text.trim(),
            script: customScript.text.trim(),
            interval: interval > 0 ? interval : undefined,
            onClick: customClick.text.trim()
          })]);
        Skein.placeBarItem(`custom-${id}`, "right");
        customName.text = "";
        customIcon.text = "";
        customScript.text = "";
        customInterval.text = "";
        customClick.text = "";
      }
    }

    ButtonRow {
      label: "Edit by hand"
      description: "~/.config/skein/bar-items.json: id, label, icon, text, script, interval, tooltip, onClick, onRightClick"
      buttonText: "Open"
      onClicked: root.backend.edit(`${Skein.home}/.config/skein/bar-items.json`)
    }

    ButtonRow {
      label: "Your own menu entries"
      description: "~/.config/skein/menu-items: one \"Label, tab, command\" per line. They are shown in the menu under the logo."
      buttonText: "Open"
      onClicked: root.backend.edit(`${Skein.home}/.config/skein/menu-items`)
    }
  }

  SettingsSection {
    title: "Reset"

    ButtonRow {
      label: "Reset the menu bar"
      description: "The default items, order and look; custom items are kept but hidden"
      buttonText: "Reset"
      onClicked: root.backend.run("skein-menubar", ["reset"])
    }
  }
}
