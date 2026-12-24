# Unlock the GNOME Keyring at login. Arch has no authselect, so add the PAM lines to the TTY login directly;
# skein-greeter does the same for the login screen.
mkdir -p "$HOME/.local/share/keyrings"
chmod 700 "$HOME/.local/share/keyrings"
printf '%s\n' "login" >"$HOME/.local/share/keyrings/default"

if [[ -f /etc/pam.d/login ]] && ! sudo grep -q pam_gnome_keyring.so /etc/pam.d/login; then
  printf '\n%s\n%s\n' \
    'auth       optional     pam_gnome_keyring.so' \
    'session    optional     pam_gnome_keyring.so auto_start' |
    sudo tee -a /etc/pam.d/login >/dev/null
fi

# Let PAM unlock a user-manager-owned keyring daemon before a graphical session starts
systemctl --user enable gnome-keyring-daemon.socket

# TODO(arch): the sliced Plymouth theme needs the `plymouth` hook in /etc/mkinitcpio.conf before
# `plymouth-set-default-theme -R` can rebuild the initramfs. Not wired up yet, so the default boot splash is
# left untouched rather than risking an unbootable initramfs.
