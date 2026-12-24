if [[ -n "${SKEIN_NO_REBOOT:-}" ]]; then
  echo "Skein installed. A restart is needed to finish."
  return 0
fi
clear
cat "$SKEIN_PATH/logo.txt"
echo
echo "You're done! Skein's login screen starts after a restart."
# install.sh pipes its output through tee, so talk to /dev/tty directly
if { gum confirm "Restart now?" </dev/tty >/dev/tty 2>&1; } 2>/dev/null; then
  systemctl reboot
else
  echo "Not restarting. Run 'systemctl reboot' when you are ready."
fi
