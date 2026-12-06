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

mkdir -p "$HOME/.config/environment.d/"
cp "./config/env-vars.conf" "$HOME/.config/environment.d/"

echo "probably a better way to do it, but just reboot and run main.sh, then amd.sh (or intel.sh)"
