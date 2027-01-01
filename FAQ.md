# Frequently Asked Questions

## How do I perform a WiFi only install?

### Fedora

If performing a WiFi only install, you will likely need to select and install the `networkmanager-submodules` group temporarily during the Fedora installation steps.
After the Fedora OS installation, `nmcli` can be used to connect to your WiFi network.

When starting the Skein install the guard check may prompt due to the extra package group being installed, this is fine to continue.
During the install Network Manager will be completely removed and replaced with the `iwd` package to handle WiFi connections.

After installation, use `iwctl` or the Wiremix TUI to reconnect to your WiFi network as usual.

> **NOTE:** There is also a chance you may be missing the correct WiFi device drivers after the initial Fedora installation, in this case, you can use the bootable media to boot into Recovery Mode and get a shell, then `chroot /mnt/sysimage`, and from there connect and install the Hardware Support package group `sudo dnf group install -y hardware-support`, or determine and install the specific drivers needed.

### Arch

During `archinstall`, choose **NetworkManager** as the network configuration and connect to your WiFi (`nmcli device wifi connect <ssid> --ask` from the live environment or after first boot).
The Skein installer enables NetworkManager and disables `systemd-networkd`, so the connection carries over.

After installation, use `nmcli`, `nmtui` or the network panel in the bar to manage connections.

> **NOTE:** If WiFi hardware isn't detected after the Arch install, install the matching firmware package (for example `linux-firmware`, or a vendor package such as `broadcom-wl`) from a chroot or a wired connection.

## Where is the documentation for Skein?

In general, Skein reimplements much of the same functionality, keybindings, etc., that is in Omarchy, and therefore the [The Omarchy Manual](https://learn.omacom.io/) can be used as a guide for Skein.

The [Hyprland Wiki](https://wiki.hypr.land) is also great reference documentation for the configuration of Hyprland.

However, the best resource for understanding Skein is to read and understand the scripts within this repository.

## How do I run the Skein scripts?

In comparison to Omarchy, Skein doesn't expose all scripts to the user to avoid cluttering bash completion.
Instead, any of the scripts can be executed by using the exposed `skein-exec` tool, e.g. `skein-exec skein-update`, which also has bash completion to help.

There is also an exposed `skeinctl` frontend CLI tool which is intended to be used to interact with most Skein functionality, however it's still a WIP which I'll continue to improve upon.
This also has help and bash completion to make things a bit nicer.

## How do I keep Skein updated?

An update button appears in the top right of the bar only when something is waiting: updates, a restart, or a check that failed. Clicking it opens a terminal and runs the update. This works on every distribution Skein supports. On NixOS it asks again before applying the new system, and shows it first when there is a flake with a `flake.lock`. Without one, the button cannot count system updates, but the update itself works.
The script can be manually run via `skeinctl update`, and will update Skein to the latest version, along with system packages, firmware, flatpaks, and cargo-installed binaries.
The update check will be performed a few times per day, however you can force an update check with `skeinctl update check`.

## Where are all the apps that are provided by default in Omarchy?

This is a conscious decision not to include all the applications and configuration options provided by Omarchy and only install functionality that would be expected of a minimal desktop environment, leaving software installation choices to the user.

## How do I install the official Omarchy themes?

Run `skeinctl theme install-omarchy`, then use `skeinctl theme list` and `skeinctl theme set <name>` to select an installed `omarchy-*` theme.
The command installs the tested Omarchy Quattro theme set by default; pass `--latest` to use the latest themes from the Quattro branch instead.

## What is Skein's Neovim setup, and do I have to use it?

No. A new computer gets an [NvChad](https://nvchad.com) setup in `~/.config/nvim`, copied once from `default/nvchad`. The files are yours from then on, and an update does not touch them.
It follows the current theme, also while it is open. The first start needs a network to download the plugins. `Space l t` opens its tutorial.
Go, TypeScript, Vue, HTML and CSS support installs itself when Go or Node (npm) is on the computer.

## How do I get NvChad on a computer that has LazyVim?

Skein leaves an existing Neovim setup alone, and LazyVim keeps following the theme. To change, move the old folders aside and copy the new setup:

```bash
mv ~/.config/nvim ~/.config/nvim.bak
mv ~/.local/share/nvim ~/.local/share/nvim.bak
mv ~/.local/state/nvim ~/.local/state/nvim.bak
cp -r --no-preserve=mode ~/.local/share/skein/default/nvchad ~/.config/nvim
```

Building its syntax colours needs `gcc` and `tree-sitter-cli`: install them with your package manager if they are missing.

## How do I turn off the weather updates?

You can use the default keybinding <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>W</kbd>, or run `skeinctl toggle weather` to disable/enable the weather feature.

## How do I configure the weather location and units?

Weather uses an approximate IP-derived location by default, however if needed, add a configuration like the example below to `~/.config/skein/config.json` to use an exact location without an IP lookup:

```json
{
  "location": {
    "latitude": 40.7128,
    "longitude": -74.006,
    "label": "New York, USA"
  },
  "weather": {
    "units": "imperial"
  }
}
```

Weather units may be `metric`, `imperial`, or `auto`.
If omitted or set to `auto`, Skein derives the measurement system from your system locale.

Forecast data is provided by [Open-Meteo](https://open-meteo.com/) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and is summarized by Skein.

## I can't see the login keyring?

Try logging out and back in again.
This should recreate the `login` keyring if it doesn't already exist in `~/.local/share/keyrings`.

The login keyring is GNOME Keyring.

## Where is the Skein default plymouth theme from?

The default plymouth theme installed is from the great theme collection at [adi1090x/plymouth-themes](https://github.com/adi1090x/plymouth-themes).
I've modified the theme to ensure it displays correctly on multi-monitor setups.
