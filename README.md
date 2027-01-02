# Skein

This is a minimal install of Hyprland for Fedora 44 and Arch Linux, based on the Omarchy implementation and patterns.

Skein is a fork of [elpritchos/omadora](https://github.com/elpritchos/omadora) (itself based on [Omarchy](https://omarchy.org) by David Heinemeier Hansson), renamed because the same theming now runs on more than one OS. One branch serves every distribution: what differs between them is in [distro/](distro/README.md), and everything else is shared.

Skein purposely does not include all the apps and features included with Omarchy, as it's intended to be a minimal install that provides core desktop functionality to allow users to build from.
However, as the implementation closely matches Omarchy, adding the extra features from Omarchy should be simple if you wish to do so.

## Preview

[![Skein desktop using the dark theme](docs/screenshots/desktop-dark.png)](docs/screenshots/)

See the [screenshot gallery](docs/screenshots/) for dark and light theme previews.

Read more about Omarchy itself at [omarchy.org](https://omarchy.org).

> **Note**
> Skein installs almost everything from the official repositories. The exceptions are Hyprland and related packages on Fedora, which come from COPR, and a few packages on Arch (such as `xfce-polkit` and `yaru-icon-theme`), which come from the AUR and are built with `yay`. The installer sets `yay` up.
> Users should perform their own due diligence with regard to accepting the risk of installing packages from these third-party sources.

## What's different from Omadora

- **Quickshell shell**: one Quickshell config provides the top bar and its panels (audio, network, Bluetooth, weather, calendar, display, agents), notifications, OSD, launcher and menus, lock screen, and the theme and wallpaper switchers. It replaces Waybar, wofi, mako and hyprlock.
- **Quickshell login screen**: greetd with a Quickshell greeter that matches the lock screen (the Skein logo, your picture and an entry box that fills with bullets), in `default/greeter`. It runs in cage, lays the monitors out itself (the form goes on the main one), takes the active theme's colors and follows theme changes, and unlocks the keyring at login (GNOME Keyring).
- **Optional AI integration**, off unless you choose it: an agents panel with usage and limits, a default coding agent with a shortcut (Settings > Agents also installs, starts, updates and removes agents, and signs in to Claude Code and Codex with their own commands), Skein's skills for your agents, and a diagnosis when an app crashes. The installer asks, and Settings > Agents (or `skein-exec skein-ai on|off`) changes it at any time. Turning it off hides and stops all of it, and keeps your agents, their logins and settings, and your own skills. Skein starts agents with their normal permission questions. `skein-core install|login|update|remove <agent>` and `skein-core default` manage the agents from a terminal, each through whatever installed it. `skein-core clean` reports what agents left of every project and changes nothing; `skein-core clean <project>` asks what to clean up for one, and backs it up first. The part of it that Linux and the Mac will share is being built in [core/](core/README.md).
- **One quiet look**: solid surfaces, thin lines and small corners, with the same text sizes, spacing and two speeds everywhere, from the bar to the login screen. Every value is in `config/quickshell/skein/Skein.qml`, and `tests/check.sh tokens` refuses values written by hand elsewhere. Themes change the colors, not the shapes. The shell's text is set in [Geist](https://github.com/vercel/geist-font) (OFL license), which ships in `default/fonts`. The cursor is [Capitaine](https://github.com/keeferrourke/capitaine-cursors) (LGPL 3 or later), which ships in `default/cursors`. Settings > Appearance has the text size and the animation speed: Off, Fast, Normal or Slow (or `skein-exec skein-motion off|fast|normal|slow`; `skein-reduce-motion on|off` still works).
- **One simple bar**: the logo and workspaces on the left, and updates, battery, Wi-Fi, the Control Center and the clock on the right. The Control Center has a row with a switch for Wi-Fi, Bluetooth, do not disturb, night light and staying awake, then sound and brightness. A click on a row's name opens its page in Settings. The logo opens a short system menu with your own entries in it (`~/.config/skein/menu-items`), which asks before it logs out, restarts or shuts down. The clock opens the calendar, the weather, your reminders and your notifications, with a dot when there are new ones. Settings > Menu bar and dock adds, moves and hides items, and goes back to the default. An update keeps the bar you already have.
- **Monochrome**: the default theme, dark and light, in greys with color only for errors, warnings and success. Its wallpapers are Skein's own.
- **More themes**: Catppuccin, Gruvbox, Nord, Tokyo Night, Rose Pine and others (see [themes/THIRD_PARTY.md](themes/THIRD_PARTY.md)).

## Installation

Start from one of these:

- **Fedora 44**, a Custom Operating System base install using the [Everything Network Installer](https://download.fedoraproject.org/pub/fedora/linux/releases/44/Everything). It is recommended to use drive encryption, disable root, and add a privileged user.
- **Arch Linux**, installed with `archinstall`, or **CachyOS** (not tested on a real install yet): a minimal profile with **no desktop environment and no display manager**, `NetworkManager` as the network backend, a privileged (sudo/wheel) user, and drive encryption if you want it. The installer stops if GDM, LightDM or Plasma Login is already enabled.

To install, run the following:

```
curl -fsSL https://raw.githubusercontent.com/FernandoJVideira/skein/master/boot.sh | bash
```

The installer asks whether to turn on the AI integration. Set `SKEIN_AI=on` or `SKEIN_AI=off` to answer beforehand.

Or install manually:

Install git (`sudo dnf install -y git` or `sudo pacman -S git`) and shallow clone the repository to the `~/.local/share/skein` directory.

```
git clone --depth 1 https://github.com/FernandoJVideira/skein ~/.local/share/skein
```

Run `~/.local/share/skein/install.sh` to install. It asks before it restarts at the end; set `SKEIN_NO_REBOOT=1` to skip the question and the restart.

> **Not done yet on Arch**
> The Plymouth boot splash and NVIDIA driver packages are not set up (NVIDIA only gets its environment variables), and update advisories (security counts) are always zero. Bluetooth, fingerprint, FIDO2 and GPU acceleration have not been tested on real hardware.

> **Tip**
> For a WiFi only install, see the [FAQ](FAQ.md) for help.

## Usage

Log in through the greeter; it starts the **Skein** session.

Everything you can set is in Settings, which the logo menu and `Super + ,` open: looks, devices, apps, accounts and updates, with your config files under Advanced. `Super + Ctrl + C` opens the Capture panel for screenshots, recording, text and colors. `skeinctl menu` opens the logo menu, and `skeinctl` lists the commands for a terminal.

Update with `skeinctl update`. Updates pull over HTTPS, so they work without an SSH agent. The bar shows a button with a count when updates are waiting, and a click installs them. It works on Fedora, Arch and NixOS; on NixOS with a `flake.lock` you see the changes and confirm first (see [distro/README.md](distro/README.md)).

Stop Skein from the system menu (Super + Esc), which asks first, or with `skeinctl session logout`, which does not.

## Shell

New installations use Zsh, with history, completion, fuzzy search, suggestions, highlighting, the Starship prompt in the current theme's colors (a `~/.config/starship.toml` of your own wins) and aliases. The plugins ship with Skein, so nothing is downloaded. Your own aliases and settings go in `~/.zshrc.d/` (`~/.bashrc.d/` for Bash), which Skein leaves alone.

Settings > Apps > Terminal changes the shell (or `skein-exec skein-shell zsh|bash`; not on NixOS, where the system configuration sets it) and turns on Vim keys on the command line. An update never changes your shell.

## Neovim and tmux

New installations get an [NvChad](https://nvchad.com) setup for Neovim that follows the current theme. It is copied once to `~/.config/nvim` and is yours from then on; the first start needs a network for its plugins. tmux starts with a description for every key, copies to the system clipboard and names the window's title. An update changes neither. Your own additions for Kitty and tmux go in `~/.config/kitty/personal.conf` and `~/.config/tmux/personal.conf`, which new installations load last. The [FAQ](FAQ.md) tells how to get the Neovim setup on a computer that has LazyVim.

## Windows, screens and Caps Lock

New installations have gaps between windows, and you can drag a window's edge to resize it. Each screen runs its own resolution at the highest refresh rate it offers, with five workspaces. `Super + H/J/K/L` moves between windows, but while tmux, Neovim or Herdr runs in the foreground of kitty, Alacritty, foot or Ghostty it sends `Ctrl + H/J/K/L` to move between their panes, so use `Super + arrows` there to move between windows.

Caps Lock is a normal Caps Lock. Settings > Input (or `skein-exec skein-caps-key caps|super|compose`) makes it a Super key or the Compose key, which types emoji and accents. As a Super key it is Caps Lock again while a game has focus, and `Super + Ctrl + F12` switches that by hand for a game Skein does not recognise.

Updating changes your Hyprland files only once: it adds a line to `~/.config/hypr/bindings.lua` that keeps the shortcuts new installations leave out. Delete the line to drop them.

## Frequently Asked Questions

Check out the [FAQ.md](FAQ.md).

## Contribution

Please feel free to submit issues and PRs for improvement.

## Credits

Skein started as [Omadora](https://github.com/elpritchos/omadora), created by [elpritchos](https://github.com/elpritchos), which is based on [Omarchy](https://omarchy.org) by David Heinemeier Hansson. This fork keeps their copyright notices in [LICENSE](LICENSE). It adds Arch support, the Quickshell shell and login screen, the macOS side and the renaming.

## License

Skein is released under the [MIT License](https://opensource.org/licenses/MIT). The upstream copyright notices stay in LICENSE, next to this fork's.
