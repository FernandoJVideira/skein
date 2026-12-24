# NetworkManager handles wired and WiFi (iwd is installed but used as its backend only if configured)
sudo systemctl enable NetworkManager.service
sudo systemctl disable systemd-networkd.service systemd-networkd-wait-online.service 2>/dev/null || true

# Services Arch leaves disabled after installing the packages
sudo systemctl enable --now power-profiles-daemon.service 2>/dev/null || sudo systemctl enable power-profiles-daemon.service
sudo systemctl enable bluetooth.service
