#!/bin/sh
# Installs test prerequisites for the current distro, then runs checks.sh.
# Run as root in a disposable Debian, Fedora or Arch container.
set -e
. /etc/os-release
case "$ID" in
	debian|ubuntu)
		apt-get update -qq
		DEBIAN_FRONTEND=noninteractive apt-get install -y -qq bash zsh git rsync \
			iproute2 gnupg ncurses-bin procps perl bash-completion ca-certificates > /dev/null ;;
	fedora)
		dnf install -y -q zsh git rsync iproute gnupg2 ncurses procps-ng \
			shadow-utils util-linux bash-completion findutils perl > /dev/null ;;
	arch|archarm)
		# pacman's syscall sandbox fails under emulation (e.g. Rosetta)
		pacman -Sy --disable-sandbox --noconfirm --needed -q zsh git rsync \
			iproute2 gnupg ncurses procps-ng bash-completion perl > /dev/null ;;
	*) echo "unsupported distro: $ID" >&2; exit 1 ;;
esac
exec bash "$(dirname "$0")/checks.sh"
