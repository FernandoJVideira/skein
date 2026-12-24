# Must be Arch Linux (or an Arch-based distro that keeps pacman and the official repos)
command -v pacman >/dev/null || abort "pacman"

# Must be x86_64 (the AUR and Hyprland's packages target it)
if [[ "$(uname -m)" != "x86_64" ]]; then
  abort "x86_64 CPU"
fi

# Should be a minimal install (no desktop environment or display manager yet)
for dm in gdm lightdm plasmalogin; do
  if systemctl is-enabled "$dm.service" &>/dev/null; then
    abort "Minimal install without a display manager ($dm is enabled)"
  fi
done
