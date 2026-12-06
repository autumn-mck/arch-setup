#!/bin/sh
set -e

. "$HOME/.config/environment.d/env-vars.conf"

systemctl --user enable --now syncthing.service

sudo systemctl enable --now NetworkManager bluetooth paccache.timer smartd btrfs-scrub@-.timer

# firewall
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw default deny routed
sudo ufw logging low
sudo ufw app default skip

sudo ufw allow syncthing

# Civ6 LAN
sudo ufw allow from 192.168.0.52 to any port 62056 proto udp
sudo ufw allow from 192.168.0.52 to any port 62900 proto udp

sudo ufw --force enable
sudo systemctl enable --now ufw.service

# use kmscon for virtual consoles
sudo mkdir -p "/etc/kmscon"
sudo cp "./config/kmscon.conf" "/etc/kmscon/kmscon.conf"
sudo systemctl disable getty@.service
sudo systemctl enable kmsconvt@.service

# git config
git config --global init.defaultBranch main
git config --global user.name >/dev/null || git config --global user.name "Autumn McKee"
git config --global user.email >/dev/null || git config --global user.email "git@mck.is"
git lfs install

# reflector
sudo mkdir -p "/etc/xdg/reflector"
sudo cp "./config/reflector.conf" "/etc/xdg/reflector/reflector.conf"
sudo mkdir -p "/etc/systemd/system/reflector.timer.d"
sudo cp "./config/reflector.timer.override" "/etc/systemd/system/reflector.timer.d/override.conf"
# sudo systemctl enable --now reflector.timer

# cachyos-rate-mirrors ranks the mirrors instead
sudo systemctl enable --now cachyos-rate-mirrors.timer

# cap the system journal
sudo mkdir -p "/etc/systemd/journald.conf.d"
sudo cp "./config/journald-size.conf" "/etc/systemd/journald.conf.d/size.conf"
sudo systemctl restart systemd-journald

# set up yay
if ! command -v yay >/dev/null 2>&1; then
	git clone https://aur.archlinux.org/yay.git
	cd yay
	makepkg -si
	cd ..
	rm -rf "./yay"
fi

xargs yay -S --needed --noconfirm < ./aur-packages

# misc
sudo ln -sf "/usr/share/fontconfig/conf.avail/75-twemoji.conf" "/etc/fonts/conf.d/75-twemoji.conf"
mkdir -p "$XDG_CONFIG_HOME/tealdeer/"
cp "./config/tealdeer_config.toml" "$XDG_CONFIG_HOME/tealdeer/config.toml"
mkdir -p "$XDG_CONFIG_HOME/kitty/"
cp "./config/kitty.conf" "$XDG_CONFIG_HOME/kitty/kitty.conf"
cp "./config/current-theme.conf" "$XDG_CONFIG_HOME/kitty/current-theme.conf"
mkdir -p "$XDG_CONFIG_HOME/fastfetch/"
cp "./config/fastfetch_config.jsonc" "$XDG_CONFIG_HOME/fastfetch/config.jsonc"
cp "./config/fastfetch_arch3.txt" "$XDG_CONFIG_HOME/fastfetch/arch3.txt"
cp "./config/hyfetch.json" "$XDG_CONFIG_HOME/hyfetch.json"
mkdir -p "$XDG_DATA_HOME"
printf 'hsts-file = %s\n' "$XDG_DATA_HOME/wget-hsts" > "$XDG_CONFIG_HOME/wgetrc"
mkdir -p "$XDG_CONFIG_HOME/Code/User/"
cp "./config/vscode_settings.json" "$XDG_CONFIG_HOME/Code/User/settings.json"
cp "./config/code-flags.conf" "$XDG_CONFIG_HOME/code-flags.conf"
printf '%s\n' "--extensions-dir=$XDG_DATA_HOME/vscode/extensions" "--shared-data-dir=$XDG_DATA_HOME/vscode/shared-data" >> "$XDG_CONFIG_HOME/code-flags.conf"
cp "./config/electron-flags.conf" "$XDG_CONFIG_HOME/electron-flags.conf"

while IFS= read -r extension; do
	[ -n "$extension" ] && code --install-extension "$extension"
done < "./config/vscode_extensions"

mkdir -p "$XDG_CONFIG_HOME/librewolf/librewolf"
cp "./config/librewolf.overrides.cfg.js" "$XDG_CONFIG_HOME/librewolf/librewolf/librewolf.overrides.cfg"

sudo mkdir -p "/etc/thunderbird/policies"
sudo cp "./config/thunderbird-policies.json" "/etc/thunderbird/policies/policies.json"

sudo mkdir -p "/etc/chromium/policies/recommended"
sudo cp "./config/helium-policy.json" "/etc/chromium/policies/recommended/helium.json"
sudo mkdir -p "/etc/chromium/policies/managed"
sudo cp "./config/helium-policy-managed.json" "/etc/chromium/policies/managed/helium.json"

pkill -x helium && sleep 2 || true
helium_profile="$XDG_CONFIG_HOME/net.imput.helium/Default"
mkdir -p "$helium_profile"
[ -f "$helium_profile/Preferences" ] || echo "{}" > "$helium_profile/Preferences"
jq -s '.[0] * .[1]' "$helium_profile/Preferences" "./config/helium-prefs.json" > "$helium_profile/Preferences.new"
mv "$helium_profile/Preferences.new" "$helium_profile/Preferences"

mkdir -p "$XDG_CONFIG_HOME/autostart/"
cp "./config/helium-preload.desktop" "$XDG_CONFIG_HOME/autostart/helium-preload.desktop"

# qBittorrent: qbt-flatten runs on each added torrent, via the Web UI
install -Dm755 "./config/qbt-flatten.py" "$HOME/.local/bin/qbt-flatten"
python3 "./config/qbt-conf.py" "$XDG_CONFIG_HOME/qBittorrent/qBittorrent.conf" "$HOME/.local/bin/qbt-flatten"

git clone --depth=1 https://github.com/vinceliuice/Colloid-gtk-theme colloid-gtk-theme
./colloid-gtk-theme/install.sh -d "$XDG_DATA_HOME/themes" -n Catppuccin -t purple -c dark -s compact --tweaks catppuccin
rm -rf ./colloid-gtk-theme

# gsettings stuff
gsettings set org.gnome.desktop.interface font-antialiasing \'rgba\'
gsettings set org.gnome.desktop.interface gtk-theme \'Catppuccin-Purple-Dark-Compact-Catppuccin\'

# syncthing
syncthing cli config folders add --id qg4t0-4eepi --label "Android Camera" --path "$HOME/Pictures/AndroidCamera"
syncthing cli config folders add --id upigg-w6x5l --label "Desktop"        --path "$HOME/Desktop"
syncthing cli config folders add --id 3yaff-abx57 --label "Documents"      --path "$HOME/Documents/Documents/"
syncthing cli config folders add --id rsjpd-6ubkv --label "music (backup)" --path "$HOME/Music/backup/"
syncthing cli config folders add --id kjmaq-xt5wt --label "music (main)"   --path "$HOME/Music/main/"
syncthing cli config folders add --id 6t4yf-vv72f --label "music (shared)" --path "$HOME/Music/shared/"
syncthing cli config folders add --id sf7cu-wwnwq --label "vault (shared)" --path "$HOME/vault/"

sh ./fish.sh
sh ./kde.sh
