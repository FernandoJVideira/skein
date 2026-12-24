# Skein

This is a minimal install of Hyprland for Fedora 44, Nobara 44 and Arch Linux, based on the Omarchy implementation and patterns.

Skein is a fork of [elpritchos/omadora](https://github.com/elpritchos/omadora) (itself based on [Omarchy](https://omarchy.org) by David Heinemeier Hansson), renamed because the same theming now runs on more than one OS. One branch serves every distribution: what differs between them is in [distro/](distro/README.md), and everything else is shared.

Skein purposely does not include all the apps and features included with Omarchy, as it's intended to be a minimal install that provides core desktop functionality to allow users to build from.
However, as the implementation closely matches Omarchy, adding the extra features from Omarchy should be simple if you wish to do so.

## Preview

[![Skein desktop using the dark theme](docs/screenshots/desktop-dark.png)](docs/screenshots/)

See the [screenshot gallery](docs/screenshots/) for dark and light theme previews.

Read more about Omarchy itself at [omarchy.org](https://omarchy.org).

> **Note**
> Skein installs almost everything from the official repositories. The exceptions are Hyprland and related packages on Fedora and Nobara, which come from COPR, and a few packages on Arch (such as `xfce-polkit` and `yaru-icon-theme`), which come from the AUR and are built with `yay`. The installer sets `yay` up.
> Users should perform their own due diligence with regard to accepting the risk of installing packages from these third-party sources.

## What's different from Omadora

- **Quickshell shell**: one Quickshell config provides the top bar and its panels (audio, network, Bluetooth, weather, calendar, display, agents), notifications, OSD, launcher and menus, lock screen, and the theme and wallpaper switchers. It replaces Waybar, wofi, mako and hyprlock.
- **Quickshell login screen**: greetd with a Quickshell greeter styled after Omarchy's login (the Skein logo, a lock and an entry box that fills with bullets), in `default/greeter`. It runs in cage, lays the monitors out itself (the form goes on the main one), takes the active theme's colors and follows theme changes, and unlocks the keyring at login (GNOME Keyring by default; on Nobara, `SKEIN_KEYRING=kwallet` keeps KWallet).
- **Dropping KDE** (Nobara): Skein runs next to the stock KDE desktop, or instead of it. `skein-remove-kde schedule` queues the removal of Plasma, its apps and the default apps Nobara ships for the next boot, before the login screen (removing Plasma Login Manager from inside a Plasma session would end that session). `skein-remove-kde remove` does it by hand from a session greetd started, with a `dnf` preview and a typed confirmation; either way the preview must not touch `nobara-*`, Hyprland, Quickshell, the gaming stack or KWallet. `skein-remove-kde clean` removes what Plasma left in your home (the scheduled run does that too).
- **Default agent and crash diagnosis**: set a default coding agent with `skein-default-agent`, and get notified with a diagnosis when an app crashes.
- **More themes**: Catppuccin, Gruvbox, Nord, Tokyo Night, Rose Pine and others (see [themes/THIRD_PARTY.md](themes/THIRD_PARTY.md)).

## Installation

Start from one of these:

- **Nobara 44**, KDE edition recommended.
- **Fedora 44**, a Custom Operating System base install using the [Everything Network Installer](https://download.fedoraproject.org/pub/fedora/linux/releases/44/Everything). It is recommended to use drive encryption, disable root, and add a privileged user.
- **Arch Linux**, installed with `archinstall`: a minimal profile with **no desktop environment and no display manager**, `NetworkManager` as the network backend, a privileged (sudo/wheel) user, and drive encryption if you want it. The installer stops if GDM, LightDM or Plasma Login is already enabled.

To install, run the following:

```
curl -fsSL https://raw.githubusercontent.com/FernandoJVideira/skein/master/boot.sh | bash
```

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

Open the menu with `skeinctl menu` (or its keybinding) to change the theme, wallpaper, defaults and more. Everything is also available from the CLI: run `skeinctl` for the list of commands.

Update with `skeinctl update`. Updates pull over HTTPS, so they work without an SSH agent.

Stop Skein by using the power menu or executing `skeinctl session logout`.

## Frequently Asked Questions

Check out the [FAQ.md](FAQ.md).

## Contribution

Please feel free to submit issues and PRs for improvement.

## Credits

Skein started as [Omadora](https://github.com/elpritchos/omadora), created by [elpritchos](https://github.com/elpritchos), which is based on [Omarchy](https://omarchy.org) by David Heinemeier Hansson. This fork keeps their copyright notices in [LICENSE](LICENSE). It adds Nobara and Arch support, the Quickshell shell and login screen, the macOS side and the renaming.

## License

Skein is released under the [MIT License](https://opensource.org/licenses/MIT). The upstream copyright notices stay in LICENSE, next to this fork's.
