#!/bin/sh
# Installs test prerequisites for the current distro, then runs checks.sh.
# Run as root in a disposable Debian, Fedora or Arch container.
set -e
. /etc/os-release
quietly() {
	"$@" > /tmp/install.log 2>&1 || { cat /tmp/install.log; return 1; }
}
case "$ID" in
	debian|ubuntu)
		export DEBIAN_FRONTEND=noninteractive
		quietly apt-get update
		quietly apt-get install -y bash zsh git rsync iproute2 gnupg ncurses-bin \
			procps perl bash-completion ca-certificates ;;
	fedora)
		quietly dnf install -y zsh git rsync iproute gnupg2 ncurses procps-ng \
			shadow-utils util-linux bash-completion findutils perl ;;
	arch|archarm)
		# pacman's syscall sandbox fails under emulation (e.g. Rosetta)
		quietly pacman -Sy --disable-sandbox --noconfirm --needed zsh git rsync \
			iproute2 gnupg ncurses procps-ng bash-completion perl ;;
	*) echo "unsupported distro: $ID" >&2; exit 1 ;;
esac
exec bash "$(dirname "$0")/checks.sh"
