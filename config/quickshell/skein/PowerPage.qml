import QtQuick

// Settings > Power & lock: power profile, idle lock and screensaver.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})

  // Each choice opens a window: an editor, a file picker or the screensaver itself
  function screensaver(choice: string): void {
    backend.external([`${Skein.skeinPath}/libexec/skein-branding-screensaver`, choice], false);
  }

  SettingsSection {
    title: "Power"
    visible: (root.sys.profiles ?? []).length > 0

    ComboRow {
      label: "Power profile"
      options: (root.sys.profiles ?? []).map(p => ({
            label: p,
            value: p
          }))
      current: root.sys.profile ?? ""
      onChosen: value => root.backend.set("profile", value, "skein-powerprofiles-set", [value])
    }
  }

  SettingsSection {
    title: "When you are away"

    SwitchRow {
      label: "Lock when idle"
      description: "Lock the screen and turn the display off after a while"
      checked: root.sys.idle ?? false
      onToggled: value => root.backend.set("idle", value, "skein-toggle-idle")
    }

    SwitchRow {
      label: "Screensaver"
      checked: root.sys.screensaver ?? true
      onToggled: value => root.backend.set("screensaver", value, "skein-toggle-screensaver")
    }

    ActionRow {
      label: "Screensaver text or picture"
      actions: [
        {
          text: "Edit text",
          run: () => root.screensaver("text")
        },
        {
          text: "Picture…",
          run: () => root.screensaver("image")
        },
        {
          text: "Default",
          run: () => root.screensaver("reset")
        }
      ]
    }
  }
}
