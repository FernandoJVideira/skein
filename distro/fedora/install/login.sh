# Setup login keyring
configure_skein_login_keyring() {
  local keyrings_dir="$HOME/.local/share/keyrings"
  local default_keyring="login"

  mkdir -p "$keyrings_dir"
  chmod 700 "$keyrings_dir"
  printf '%s\n' "$default_keyring" >"$keyrings_dir/default"

  # greetd's PAM file is handled by skein-greeter, so Nobara keeps its authselect profile
  [[ $DISTRO_ID == "nobara" ]] && return 0

  local profile_name="skein"
  local profile_id="custom/$profile_name"
  local profile_dir="/etc/authselect/custom/$profile_name"
  local postlogin="$profile_dir/postlogin"
  local keyring_auth_line='auth        optional                   pam_gnome_keyring.so only_if=login                   {include if "with-pam-gnome-keyring"}'

  if ! sudo test -d "$profile_dir"; then
    sudo authselect create-profile "$profile_name" -b local --symlink-meta
  fi

  if ! sudo grep -Eq '^[[:space:]]*auth[[:space:]]+optional[[:space:]]+pam_gnome_keyring\.so([[:space:]].*)?$' "$postlogin"; then
    printf '\n%s\n' "$keyring_auth_line" | sudo tee -a "$postlogin" >/dev/null
  fi

  sudo authselect select "$profile_id" \
    with-silent-lastlog \
    with-mdns4 \
    with-pam-gnome-keyring

  sudo authselect apply-changes
}

# Nobara with KWallet keeps the display manager's keyring setup
if [[ $DISTRO_ID != "nobara" || "${SKEIN_KEYRING:-gnome}" == "gnome" ]]; then
  configure_skein_login_keyring
fi
unset -f configure_skein_login_keyring

source "$DISTRO_DIR/install/selinux.sh"

# Nobara keeps its own boot splash, which also avoids rebuilding its initramfs
if [[ $DISTRO_ID != "nobara" ]]; then
  # Let PAM unlock a user-manager-owned keyring daemon before a graphical session starts
  systemctl --user enable gnome-keyring-daemon.socket

  if [[ "$(plymouth-set-default-theme)" != "sliced" ]]; then
    skein-exec skein-refresh-plymouth
  fi
fi
