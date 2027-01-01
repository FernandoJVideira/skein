import QtQuick

// Settings > Apps: the default browser, terminal and editor, and installing and removing apps.
SettingsPage {
  id: root

  readonly property var sys: backend?.sysState ?? ({})

  // These scripts wait for a key themselves, so the presentation terminal would ask twice
  function picker(script: string): void {
    backend.external(["xdg-terminal-exec", "--app-id=org.skein.terminal", `${Skein.skeinPath}/libexec/${script}`], false);
  }

  function terminal(script: string): void {
    backend.terminal(`${Skein.skeinPath}/libexec/${script}`);
  }

  function entries(names: var): var {
    return names.map(n => ({
          label: n[0],
          value: n[1]
        }));
  }

  SettingsSection {
    title: "Default apps"

    ComboRow {
      label: "Browser"
      options: root.entries([["Chromium", "chromium"], ["Firefox", "firefox"], ["Helium", "helium"], ["Brave", "brave"], ["Brave Origin", "brave-origin"], ["Chrome", "chrome"], ["Edge", "edge"], ["Zen", "zen"]])
      current: root.sys.browser ?? ""
      onChosen: value => root.backend.set("browser", value, "skein-default-browser", [value])
    }

    ComboRow {
      label: "Terminal"
      options: root.entries([["Alacritty", "alacritty"], ["Foot", "foot"], ["Ghostty", "ghostty"], ["Kitty", "kitty"]])
      current: root.sys.terminal ?? ""
      onChosen: value => root.backend.set("terminal", value, "skein-default-terminal", [value])
    }

    ComboRow {
      label: "Editor"
      options: root.entries([["Neovim", "nvim"], ["Vim", "vim"], ["Helix", "helix"], ["Emacs", "emacs"], ["VSCode", "code"], ["Zed", "zed"]])
      current: root.sys.editor ?? ""
      onChosen: value => root.backend.set("editor", value, "skein-default-editor", [value])
    }
  }

  SettingsSection {
    title: "Terminal"

    // The window closes for the terminal and reads the real login shell when it opens again
    ComboRow {
      visible: root.sys.mutable ?? false
      label: "Shell"
      options: root.entries([["Zsh", "zsh"], ["Bash", "bash"]])
      current: root.sys.shell ?? ""
      onChosen: value => {
        if (value !== current) {
          root.terminal(`skein-shell ${value}`);
        }
      }
    }

    SwitchRow {
      label: "Vim keys on the command line"
      description: "Zsh only. Applies to new terminal windows"
      checked: root.sys.vimKeys ?? false
      onToggled: value => root.backend.set("vimKeys", value, "skein-toggle", ["zsh-vi-mode"])
    }
  }

  SettingsSection {
    title: "Install and remove"

    ActionRow {
      visible: Skein.tools.includes("flatpak")
      label: "Apps from Flathub"
      actions: [
        {
          text: "Install…",
          run: () => root.picker("skein-flatpak-install")
        },
        {
          text: "Remove…",
          run: () => root.picker("skein-flatpak-remove")
        }
      ]
    }

    ActionRow {
      visible: root.sys.mutable ?? false
      label: "System packages"
      actions: [
        {
          text: "Install…",
          run: () => root.picker("skein-pkg-install")
        },
        {
          text: "Remove…",
          run: () => root.picker("skein-pkg-remove")
        }
      ]
    }

    ActionRow {
      label: "Web apps"
      description: "A website in its own window"
      actions: [
        {
          text: "Add…",
          run: () => root.terminal("skein-webapp-install")
        },
        {
          text: "Remove…",
          run: () => root.terminal("skein-webapp-remove")
        }
      ]
    }

    ActionRow {
      label: "Terminal apps"
      description: "A terminal program with its own icon"
      actions: [
        {
          text: "Add…",
          run: () => root.terminal("skein-tui-install")
        },
        {
          text: "Remove…",
          run: () => root.terminal("skein-tui-remove")
        }
      ]
    }
  }
}
