import QtQuick

// Settings > Notifications: silence and the sound.
SettingsPage {
  id: root

  readonly property bool customSound: Skein.notificationSound.startsWith("/")
  readonly property var soundOptions: {
    const named = [
      ["default", "Default"],
      ["message", "Message"],
      ["bell", "Bell"],
      ["complete", "Complete"],
      ["dialog-information", "Information"],
      ["window-attention", "Attention"],
      ["device-added", "Device added"],
      ["service-login", "Chime"],
      ["off", "Off"]
    ].map(entry => ({
          label: entry[1],
          value: entry[0]
        }));
    // A picked file gets its own entry so the list shows what is set
    return customSound ? [
      {
        label: "Custom file",
        value: Skein.notificationSound
      }
    ].concat(named) : named;
  }

  SettingsSection {
    SwitchRow {
      label: "Silence notifications"
      description: "They still arrive in the list under the clock"
      checked: Skein.silenced
      onToggled: value => Skein.silenced = value
    }

    ComboRow {
      label: "Sound"
      description: "Played when a notification arrives. Silenced notifications stay quiet."
      options: root.soundOptions
      current: Skein.notificationSound
      onChosen: value => {
        Skein.setBar("notificationSound", value);
        Skein.playNotificationSound(value);
      }
    }

    ButtonRow {
      label: "Your own sound"
      description: root.customSound ? Skein.notificationSound.split("/").pop() : "Pick any audio file from your computer"
      buttonText: "Choose…"
      onClicked: root.backend.external([`${Skein.skeinPath}/libexec/skein-notification-sound`, "choose"], true)
    }

    ButtonRow {
      label: "Listen to it"
      enabled: Skein.notificationSound !== "off"
      buttonText: "Play"
      onClicked: Skein.playNotificationSound("")
    }
  }
}
