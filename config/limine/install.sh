#!/bin/sh
#   ./install.sh             install limine beside the current boot loader
#   ./install.sh fallback    also make it the firmware's fallback loader
set -e
cd "$(dirname "$0")"

esp="$(sudo bootctl --print-esp-path)"
own="$esp/EFI/limine/BOOTX64.EFI"
fallback="$esp/EFI/BOOT/BOOTX64.EFI"

if [ "$esp" != /boot ]; then
	echo "the boot partition is at $esp, but limine-deploy.hook assumes /boot: edit it first" >&2
	exit 1
fi

if [ "${1:-}" = fallback ]; then
	sudo test -e "$own" || { echo "run ./install.sh first, and boot with Limine once" >&2; exit 1; }
	if sudo cmp -s "$own" "$fallback"; then
		echo "Limine is already the fallback loader"
		exit 0
	fi
	sudo cp "$fallback" "$fallback.before-limine"
	sudo cp "$own" "$fallback"
	echo "Limine is now the fallback loader; the previous one is $fallback.before-limine"
	exit 0
fi

# every image in the config has to exist
missing=0
for path in $(sed -n 's/^ *path: boot():\(.*\)$/\1/p' ./limine.conf); do
	if ! sudo test -e "$esp$path"; then
		echo "limine.conf boots $path, which isn't on $esp" >&2
		missing=1
	fi
done
[ "$missing" = 0 ] || exit 1

sudo pacman -S --needed --noconfirm limine efibootmgr

sudo install -Dm644 /usr/share/limine/BOOTX64.EFI "$own"
sudo install -Dm644 ./limine.conf "$esp/limine/limine.conf"
sudo install -Dm644 ./renders/textmode.png "$esp/limine/wallpaper.png"
sudo install -Dm644 ./limine-deploy.hook /etc/pacman.d/hooks/99-limine-deploy.hook

# firmware boot entry
if ! sudo efibootmgr | grep -q '\\EFI\\limine\\BOOTX64.EFI'; then
	device="$(findmnt -no SOURCE "$esp")"
	sudo efibootmgr --create --disk "/dev/$(lsblk -no PKNAME "$device")" \
		--part "$(cat "/sys/class/block/$(basename "$device")/partition")" \
		--label "Limine" --loader '\EFI\limine\BOOTX64.EFI' --unicode >/dev/null
fi
sudo efibootmgr | grep -E 'BootOrder|Limine'

echo "installed. Reboot: the Limine menu should come up. If it doesn't boot, choose the other"
echo "entry from the firmware's boot menu (F12 on a Framework) to get the old boot loader."
