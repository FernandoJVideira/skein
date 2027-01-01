import QtQuick
import Quickshell

// Settings > Advanced: edit your own config files, or restore their defaults.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})
  readonly property string home: Quickshell.env("HOME")
  // The row that is asking before it restores
  property string asking: ""

  readonly property var files: [
    {
      key: "hypr",
      label: "Windows and looks",
      description: "Hyprland",
      path: ".config/hypr/looknfeel.lua",
      refresh: "skein-refresh-hyprland",
      question: "Restore all Hyprland files?",
      note: "Your shortcuts, input and display files too. Copies are kept."
    },
    {
      key: "bindings",
      label: "Keyboard shortcuts",
      path: ".config/hypr/bindings.lua"
    },
    {
      key: "hypridle",
      label: "Locking when idle",
      description: "Hypridle",
      path: ".config/hypr/hypridle.conf",
      refresh: "skein-refresh-hypridle",
      restart: "skein-restart-hypridle"
    },
    {
      key: "hyprsunset",
      label: "Night light",
      description: "Hyprsunset",
      path: ".config/hypr/hyprsunset.conf",
      refresh: "skein-refresh-hyprsunset",
      restart: "skein-restart-hyprsunset"
    },
    {
      key: "bar",
      label: "Menu bar",
      description: "Quickshell",
      path: ".config/quickshell/skein/Bar.qml",
      refresh: "skein-refresh-bar",
      restart: "skein-restart-bar",
      question: "Restore the whole menu bar?",
      note: "Copies of your changed files are kept."
    },
    {
      key: "compose",
      label: "Compose key",
      description: "XCompose",
      path: ".XCompose",
      restart: "skein-restart-xcompose"
    },
    {
      key: "tmux",
      label: "Tmux",
      refresh: "skein-refresh-tmux"
    },
    {
      key: "plymouth",
      label: "Start-up screen",
      description: "Plymouth",
      refresh: "skein-refresh-plymouth",
      question: "Restore the default start-up screen?",
      note: "Your changes to it are lost. It needs your password."
    },
    {
      key: "menuitems",
      label: "Your own menu entries",
      description: "They appear under the logo",
      path: ".config/skein/menu-items"
    }
  ]
  // A read-only file keeps its row for Restart
  readonly property var shown: files.filter(f => canChange(f.key) || !!f.restart)

  function canChange(key: string): bool {
    return key === "plymouth" ? (sys.mutable ?? false) : (sys.editable ?? []).includes(key);
  }

  function actions(file: var): var {
    if (asking === file.key) {
      const cancel = {
        text: "Cancel",
        run: () => root.asking = ""
      };
      const restore = {
        text: "Restore",
        run: () => {
          root.asking = "";
          root.backend.terminal(`${Skein.skeinPath}/libexec/${file.refresh}`);
        }
      };
      // The buttons sit at the right, so this order puts Cancel where the first Restore was: a double click restores nothing
      return file.restart ? [cancel, restore] : [restore, cancel];
    }
    const list = [];
    if (file.path && canChange(file.key)) {
      list.push({
        text: "Edit",
        run: () => root.backend.edit(`${root.home}/${file.path}`)
      });
    }
    if (file.refresh && canChange(file.key)) {
      list.push({
        text: "Restore",
        run: () => root.asking = file.key
      });
    }
    if (file.restart) {
      list.push({
        text: "Restart",
        run: () => root.backend.run(file.restart)
      });
    }
    return list;
  }

  Connections {
    target: root.backend

    function onActiveChanged(): void {
      root.asking = "";
    }
  }

  Text {
    width: parent.width
    leftPadding: Skein.spaceXs
    wrapMode: Text.WordWrap
    text: "For people who like files. Nothing here is needed for daily use."
    color: Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
  }

  Text {
    visible: root.sys.mutable === false && !(root.sys.editable ?? []).includes("hypr")
    width: parent.width
    leftPadding: Skein.spaceXs
    wrapMode: Text.WordWrap
    text: "Some of these files belong to SkeinOS here, and are set in its Nix configuration."
    color: Skein.muted
    font.family: Skein.fontFamily
    font.pointSize: Skein.textBody
  }

  SettingsSection {
    title: "Your own files"
    visible: root.shown.length > 0

    Repeater {
      model: root.shown

      ActionRow {
        required property var modelData
        readonly property bool asking: root.asking === modelData.key

        label: asking ? (modelData.question ?? "Restore the default?") : modelData.label
        description: asking ? (modelData.note ?? "A copy of your file is kept.") : (modelData.description ?? "")
        actions: root.actions(modelData)
      }
    }
  }
}
