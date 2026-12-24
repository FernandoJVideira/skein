# Install base packages from the official repositories
mapfile -t packages < <(distro_list base.packages)
sudo pacman -S --needed --noconfirm "${packages[@]}"

# Install AUR packages
mapfile -t packages < <(distro_list aur.packages)
yay -S --needed --noconfirm "${packages[@]}"
