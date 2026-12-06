#!/bin/sh
set -e

# disable the fucking BEEEEEEP
sudo cp "./config/nobeep.conf" "/etc/modprobe.d/nobeep.conf"

# pacman config
sudo sed -i \
	-e '/^Color$/d' \
	-e '/^ILoveCandy$/d' \
	-e '/^ParallelDownloads = [0-9][0-9]*$/d' \
	-e '/^VerbosePkgLists$/d' \
	/etc/pacman.conf
sudo sed -i '/^# Misc options/a Color\nILoveCandy\nParallelDownloads = 5\nVerbosePkgLists' /etc/pacman.conf

# enable multilib
sudo sed -i '/^#\[multilib\]$/,/^#Include/ s/^#//' /etc/pacman.conf

# reflector
sudo pacman -Syu --needed --noconfirm reflector rsync
sudo reflector --save /etc/pacman.d/mirrorlist --latest 30 --sort rate

# cachy repos
if ! grep -q '^\[cachyos\]' /etc/pacman.conf; then
	curl https://mirror.cachyos.org/cachyos-repo.tar.xz -o cachyos-repo.tar.xz
	tar xvf cachyos-repo.tar.xz && cd cachyos-repo
	sudo ./cachyos-repo.sh
	cd ..
	rm -rf ./cachyos-repo ./cachyos-repo.tar.xz
fi

# chaotic-aur
if ! grep -q '^\[chaotic-aur\]' /etc/pacman.conf; then
	sudo pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com
	sudo pacman-key --lsign-key 3056513887B78AEB
	sudo pacman -U --noconfirm \
		'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst' \
		'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst'
	printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' | sudo tee -a /etc/pacman.conf >/dev/null
fi

# base packages
sudo pacman -Syu --needed --noconfirm $(cat ./packages | grep --invert-match "#" | grep .)

# cachyos kernels as unified kernel images, booted by limine.
# presets must exist before the packages are installed
esp="$(sudo bootctl --print-esp-path)"
sudo mkdir -p "$esp/EFI/Linux"
if [ ! -e /etc/kernel/cmdline ]; then
	# the running command line, minus what the boot loader added
	sed -E -e 's/(^| )(initrd|BOOT_IMAGE)=[^ ]*//g' -e 's/^ *//' /proc/cmdline | sudo tee /etc/kernel/cmdline >/dev/null
fi
if [ ! -e /etc/mkinitcpio.d/linux-cachyos.preset ]; then
	printf '%s\n' \
		'ALL_kver="/boot/vmlinuz-linux-cachyos"' \
		"PRESETS=('default')" \
		"default_uki=\"$esp/EFI/Linux/arch-cachyos.efi\"" \
		| sudo tee /etc/mkinitcpio.d/linux-cachyos.preset >/dev/null
fi
# lts is the spare, with a fallback image
if [ ! -e /etc/mkinitcpio.d/linux-cachyos-lts.preset ]; then
	printf '%s\n' \
		'ALL_kver="/boot/vmlinuz-linux-cachyos-lts"' \
		"PRESETS=('default' 'fallback')" \
		"default_uki=\"$esp/EFI/Linux/arch-cachyos-lts.efi\"" \
		"fallback_uki=\"$esp/EFI/Linux/arch-cachyos-lts-fallback.efi\"" \
		'fallback_options="-S autodetect"' \
		| sudo tee /etc/mkinitcpio.d/linux-cachyos-lts.preset >/dev/null
fi

sudo pacman -S --needed --noconfirm systemd-ukify linux-cachyos linux-cachyos-headers linux-cachyos-lts linux-cachyos-lts-headers

sh ./config/limine/install.sh

mkdir -p "$HOME/.config/environment.d/"
cp "./config/env-vars.conf" "$HOME/.config/environment.d/"

echo "probably a better way to do it, but just reboot and run main.sh, then amd.sh (or intel.sh)"
echo "once limine has booted: ./config/limine/install.sh fallback, to also make it the firmware's fallback loader"
