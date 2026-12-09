#!/bin/sh
# Installs test prerequisites for the current distro, then runs checks.sh.
# Run as root in a disposable Debian, Fedora or Arch container.
set -e
. /etc/os-release
quietly() {
	"$@" > /tmp/install.log 2>&1 || { cat /tmp/install.log; return 1; }
}
# CI runners may mount the host's CA bundle read-only over /etc/ssl/certs,
# where installing ca-certificates fails; the mounted bundle is enough then
certs=ca-certificates
[ -w /etc/ssl/certs ] || [ ! -e /etc/ssl/certs ] || certs=
case "$ID" in
	debian|ubuntu)
		export DEBIAN_FRONTEND=noninteractive
		quietly apt-get update
		quietly apt-get install -y --no-install-recommends bash zsh git rsync iproute2 gnupg ncurses-bin \
			procps perl bash-completion $certs ;;
	fedora)
		quietly dnf install -y zsh git rsync iproute gnupg2 ncurses procps-ng \
			shadow-utils util-linux bash-completion findutils perl ;;
	arch|archarm)
		# pacman's syscall sandbox fails under emulation (e.g. Rosetta)
		quietly pacman -Sy --disable-sandbox --noconfirm --needed zsh git rsync \
			iproute2 gnupg ncurses procps-ng bash-completion perl ;;
	*) echo "unsupported distro: $ID" >&2; exit 1 ;;
esac
# Some CI runners start jobs with umask 000; test under it everywhere so
# permission-sensitive setup (GnuPG, zsh's compinit) is always exercised
umask 000
exec bash "$(dirname "$0")/checks.sh"
