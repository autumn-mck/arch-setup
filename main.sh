#!/bin/sh
set -e

. "$HOME/.config/environment.d/env-vars.conf"

systemctl --user enable --now syncthing.service

sudo systemctl enable --now NetworkManager bluetooth paccache.timer smartd btrfs-scrub@-.timer

sudo sed -i 's/^#WIRELESS_REGDOM="FR"/WIRELESS_REGDOM="FR"/' /etc/conf.d/wireless-regdom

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
git config --global push.autoSetupRemote true
git config --global rerere.enabled true
git config --global merge.conflictStyle zdiff3
git config --global diff.algorithm histogram
git config --global diff.colorMoved default
git config --global fetch.prune true
git config --global pull.rebase true
git config --global rebase.autoStash true
git config --global rebase.autoSquash true
git config --global branch.sort -committerdate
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

# boot splash
sudo rm -rf /usr/share/plymouth/themes/textmode
sudo cp -r ./config/plymouth/textmode /usr/share/plymouth/themes/textmode
# plymouth hook goes right after udev, or the console blanks the screen first
sudo sed -i -E '/^HOOKS=/{s/ plymouth\>//;s/\<(udev|systemd)\>/& plymouth/}' /etc/mkinitcpio.conf
# no kms hook: waiting for the graphics driver delays boot by ~3s
sudo sed -i -E '/^HOOKS=/s/ kms\>//' /etc/mkinitcpio.conf
if [ -e /etc/kernel/cmdline ] && ! grep -qw splash /etc/kernel/cmdline; then
	sudo sed -i '1s/$/ quiet splash/' /etc/kernel/cmdline
fi
# Framework 13, 2880x1920 panel: boot at 60 Hz with DSC off (0x4), matching the firmware,
# so the screen never goes black. 0x10 turns off PSR
if [ -e /etc/kernel/cmdline ] && grep -q '^Laptop 13 (AMD' /sys/class/dmi/id/product_name 2>/dev/null \
	&& grep -qx 2880x1920 /sys/class/drm/card*-eDP-1/modes 2>/dev/null; then
	mask="$(grep -o 'amdgpu\.dcdebugmask=[^ ]*' /etc/kernel/cmdline | head -n 1 | cut -d= -f2)"
	mask="$(printf '0x%x' "$(( ${mask:-0x10} | 0x4 ))")"
	sudo sed -i -E -e 's/ ?amdgpu\.dcdebugmask=[^ ]*//g' -e 's/ ?video=eDP-1:[^ ]*//g' \
		-e "1s/\$/ amdgpu.dcdebugmask=$mask video=eDP-1:2880x1920@60/" /etc/kernel/cmdline
fi
# the theme is drawn 1:1, so no hidpi scaling
sudo mkdir -p /etc/plymouth
[ -e /etc/plymouth/plymouthd.conf ] || echo "[Daemon]" | sudo tee /etc/plymouth/plymouthd.conf >/dev/null
sudo sed -i '/^DeviceScale=/d' /etc/plymouth/plymouthd.conf
sudo sed -i '/^\[Daemon\]/a DeviceScale=1' /etc/plymouth/plymouthd.conf
# picture the kernel image draws at start
sudo install -Dm644 ./config/limine/renders/handoff.bmp /etc/kernel/handoff.bmp
[ -e /etc/kernel/uki.conf ] || echo "[UKI]" | sudo tee /etc/kernel/uki.conf >/dev/null
sudo sed -i '/^Splash=/d' /etc/kernel/uki.conf
sudo sed -i '/^\[UKI\]/a Splash=/etc/kernel/handoff.bmp' /etc/kernel/uki.conf
# keep the last frame up until the login screen draws
sudo rm -f /etc/systemd/system/plymouth-quit.service.d/retain-splash.conf
sudo install -Dm644 ./config/plymouth/handover.conf /etc/systemd/system/plymouth-quit.service.d/handover.conf
sudo install -Dm644 ./config/plymouth/plymouth-quit-late.service /etc/systemd/system/plymouth-quit-late.service
sudo systemctl daemon-reload
sudo systemctl enable plymouth-quit-late.service
# don't make the login screen wait for the network
sed 's/ network\.target//' /usr/lib/systemd/system/systemd-user-sessions.service \
	| sudo tee /etc/systemd/system/systemd-user-sessions.service >/dev/null
# Framework 13: login screen at 60 Hz too, so 120 Hz starts with the desktop
if grep -q '^Laptop 13 (AMD' /sys/class/dmi/id/product_name 2>/dev/null \
	&& grep -qx 2880x1920 /sys/class/drm/card*-eDP-1/modes 2>/dev/null; then
	sudo install -Dm644 -o plasmalogin -g plasmalogin ./config/plasmalogin-kwinoutputconfig.json \
		/var/lib/plasmalogin/.config/kwinoutputconfig.json
fi
# -R rebuilds the boot images
sudo plymouth-set-default-theme -R textmode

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
