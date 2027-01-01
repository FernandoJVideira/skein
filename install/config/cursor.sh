# The cursor ships with Skein, so there is nothing to download
cursor_theme="$HOME/.local/share/icons/capitaine-cursors"

# A link belongs to whatever manages it
if [[ ! -L $cursor_theme ]] &&
  ! { rm -rf "$cursor_theme" && mkdir -p "${cursor_theme%/*}" &&
    cp -R "$SKEIN_PATH/default/cursors/capitaine-cursors" "$cursor_theme"; }; then
  echo "Warning: failed to install the cursor theme; continuing."
fi

if ! gsettings set org.gnome.desktop.interface cursor-theme capitaine-cursors; then
  echo "Warning: failed to set the cursor theme; continuing."
fi

unset cursor_theme
