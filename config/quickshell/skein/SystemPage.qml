import QtQuick
import QtQuick.Controls.impl as ControlsImpl
import Quickshell
import Quickshell.Io

// Settings > System: updates, time zone, about this computer and help.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})
  property string updates: "Checking…"

  // The guide of the running system; others get no row
  readonly property var guides: ({
      nixos: ["SkeinOS and NixOS", "https://wiki.nixos.org"],
      skeinos: ["SkeinOS and NixOS", "https://wiki.nixos.org"],
      fedora: ["Fedora", "https://docs.fedoraproject.org"],
      arch: ["Arch", "https://wiki.archlinux.org"],
      cachyos: ["CachyOS", "https://wiki.archlinux.org"]
    })
  readonly property var help: [["Skein", "https://github.com/FernandoJVideira/skein"], guides[sys.distro], ["Hyprland", "https://wiki.hypr.land"], ["Zsh", "https://zsh.sourceforge.io/Doc/"], ["Neovim", "https://neovim.io/doc/user/quickref.html"], ["Tmux", "https://github.com/tmux/tmux/wiki"]].filter(h => h)

  function showUpdates(output: string): void {
    try {
      const state = JSON.parse(output.trim());
      if (state.text !== "") {
        updates = `${state.text} update${state.text === "1" ? "" : "s"}`;
      } else {
        updates = ({
            "updated": "Up to date",
            "reboot-required": "Restart needed",
            "relaunch-required": "Log out needed",
            "unchecked": "Not checked yet"
          })[state.alt] ?? "Could not check";
      }
    } catch (e) {
      updates = "Could not check";
    }
  }

  Process {
    id: updateProc

    command: [`${Skein.skeinPath}/libexec/waybar/skein-waybar-update`]
    stdout: StdioCollector {
      onStreamFinished: root.showUpdates(text)
    }
  }

  property var info: ({})
  property string packages: "…"

  function line(value: var): string {
    return Array.isArray(value) ? value.join("\n") : (value ?? "");
  }

  Component.onCompleted: {
    infoProc.running = true;
    packagesProc.running = true;
    updateProc.running = true;
  }

  // Counting packages is slow the first time, so it loads after the rest of the page
  Process {
    id: packagesProc

    command: [`${Skein.skeinPath}/libexec/skein-about-packages`]
    stdout: StdioCollector {
      onStreamFinished: root.packages = text.trim()
    }
  }

  Process {
    id: infoProc

    command: [`${Skein.skeinPath}/libexec/skein-about-info`]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.info = JSON.parse(text.trim());
        } catch (e) {
          // keep empty
        }
      }
    }
  }

  SettingsSection {
    title: "Software update"

    ButtonRow {
      label: root.updates
      buttonText: "Update now"
      onClicked: {
        root.backend.close();
        Skein.run(Skein.updateCommand);
      }
    }

    SwitchRow {
      label: "Look for updates by itself"
      checked: root.sys.updateCheck ?? true
      onToggled: value => root.backend.set("updateCheck", value, "skein-toggle-update-check")
    }
  }

  SettingsSection {
    title: "Date and time"
    visible: !!root.sys.timezone

    SettingsRow {
      label: "Time zone"

      Row {
        spacing: Skein.spaceS

        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: root.sys.timezone ?? ""
          color: Skein.muted
          font.family: Skein.fontFamily
          font.pointSize: Skein.textBody
        }

        SmallButton {
          text: "Change…"
          onClicked: root.backend.terminal(`${Skein.skeinPath}/libexec/skein-tz-select`)
        }
      }
    }
  }

  SettingsSection {
    title: "This computer"

    SettingsRow {
      label: root.info.osName ?? ""
      description: root.info.osVersion ?? ""

      leading: Loader {
        width: active ? Math.round(40 * Skein.textScale) : 0
        height: width
        active: !!root.info.logo

        sourceComponent: ControlsImpl.IconImage {
          source: `file://${root.info.logo}`
          sourceSize: Qt.size(256, 256)
          fillMode: Image.PreserveAspectFit
          smooth: true
          color: Skein.accent
        }
      }
    }

    EditableRow {
      label: "Name"
      description: "Changing it needs your password; open terminals show the new name once restarted."
      value: root.info.host ?? ""
      placeholder: "hostname"
      onAccepted: text => {
        // The password prompt would open under this window, so it steps aside and comes back after
        root.backend.external([`${Skein.skeinPath}/libexec/skein-hostname`, "set", text], true);
      }
    }

    InfoRow {
      label: "Model"
      value: root.info.model ?? ""
    }

    InfoRow {
      label: "Processor"
      value: root.info.cpu ?? ""
    }

    InfoRow {
      label: "Graphics"
      value: root.line(root.info.gpus)
    }

    InfoRow {
      label: "Memory"
      value: root.info.memory ?? ""
    }

    InfoRow {
      label: "Storage"
      description: "Root partition"
      value: root.info.disk ?? ""
    }

    InfoRow {
      label: "Displays"
      value: root.line(root.info.screens)
    }

    InfoRow {
      label: "Operating system"
      value: root.info.os ?? ""
    }

    InfoRow {
      label: "Based on"
      value: root.info.base ?? ""
    }

    InfoRow {
      label: "Kernel"
      value: root.info.kernel ?? ""
    }

    InfoRow {
      label: "Architecture"
      value: root.info.arch ?? ""
    }

    InfoRow {
      label: "Packages"
      value: root.packages
    }

    InfoRow {
      label: "Uptime"
      value: root.info.uptime ?? ""
    }

    InfoRow {
      label: "Skein"
      value: root.info.skein ?? ""
    }

    InfoRow {
      label: "Hyprland"
      value: root.info.hyprland ?? ""
    }

    InfoRow {
      label: "Quickshell"
      value: root.info.quickshell ?? ""
    }

    InfoRow {
      label: "Session"
      value: root.info.session ?? ""
    }

    InfoRow {
      label: "User shell"
      value: `${root.info.user ?? ""} · ${root.info.shell ?? ""}`
    }
  }

  SettingsSection {
    title: "Help"

    Repeater {
      model: root.help

      ButtonRow {
        required property var modelData

        label: modelData[0]
        buttonText: "Open"
        onClicked: root.backend.external([`${Skein.skeinPath}/libexec/skein-launch-webapp`, modelData[1]], false)
      }
    }
  }
}
