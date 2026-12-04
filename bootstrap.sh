#!/usr/bin/env bash

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

# Opt-in features as "name:description". Each maps to DOTFILES_<NAME>=1 in
# ~/.features, which both shells source at startup.
features=(
	"gpg:GnuPG config, gpg-agent, and gpg-agent as the SSH agent"
	"sops:sops-enc / sops-dec helpers for sops + age"
	"agents:commands to clean coding-agent sessions, history and memories"
)

usage() {
	cat <<-EOF
	usage: $0 [options]

	  -f, --force          don't ask before overwriting files or for features
	  -n, --dry-run        show what would be copied; change nothing
	  -w, --with FEATURES  enable only these features (comma-separated,
	                       repeatable); skips the feature questions
	      --all            enable every feature
	      --none           disable every feature
	  -h, --help           show this help

	Features:
	EOF
	for f in "${features[@]}"; do
		printf '  %-8s %s\n' "${f%%:*}" "${f#*:}"
	done
	cat <<-EOF

	Without --with/--all/--none, you are asked about each feature (default:
	its current setting in ~/.features, else no). With --force or --dry-run,
	the current settings are kept.
	EOF
}

featureVar() {
	echo "DOTFILES_$(echo "$1" | tr '[:lower:]' '[:upper:]')"
}

isFeature() {
	for f in "${features[@]}"; do
		[ "${f%%:*}" = "$1" ] && return 0
	done
	return 1
}

force=0
dryrun=0
selected=0 # 1 when features were chosen by flags
all=0
with=()
while [ $# -gt 0 ]; do
	case "$1" in
		-f|--force) force=1 ;;
		-n|--dry-run) dryrun=1 ;;
		-w|--with)
			[ -n "$2" ] || { usage >&2; exit 1; }
			with+=("$2")
			selected=1
			shift ;;
		--with=*) with+=("${1#*=}"); selected=1 ;;
		--all) all=1; selected=1 ;;
		--none) selected=1 ;;
		-h|--help) usage; exit 0 ;;
		*) usage >&2; exit 1 ;;
	esac
	shift
done
with=(${with[*]//,/ })

for name in "${with[@]}"; do
	if ! isFeature "$name"; then
		echo "unknown feature: $name (see --help)" >&2
		exit 1
	fi
done

[ -r ~/.features ] && source ~/.features

isOn() {
	local var
	var=$(featureVar "$1")
	[ "${!var:-0}" = 1 ]
}

setFeature() {
	printf -v "$(featureVar "$1")" '%s' "$2"
}

selectFromFlags() {
	local f name value w
	for f in "${features[@]}"; do
		name=${f%%:*}
		value=$all
		for w in "${with[@]}"; do
			[ "$w" = "$name" ] && value=1
		done
		setFeature "$name" "$value"
	done
}

askFeatures() {
	local f name prompt
	echo "Choose optional features:"
	for f in "${features[@]}"; do
		name=${f%%:*}
		if isOn "$name"; then prompt="[Y/n]"; else prompt="[y/N]"; fi
		read -r -p "  ${name}: ${f#*:}? ${prompt} " -n 1
		[ -n "$REPLY" ] && echo ""
		case "$REPLY" in
			[Yy]) setFeature "$name" 1 ;;
			[Nn]) setFeature "$name" 0 ;;
		esac
	done
}

writeFeatures() {
	local f
	{
		echo "# Written by dotfiles bootstrap.sh; re-run it to change features."
		for f in "${features[@]}"; do
			echo "$(featureVar "${f%%:*}")=$(isOn "${f%%:*}" && echo 1 || echo 0)"
		done
	} > ~/.features
}

showFeatures() {
	local f on=()
	for f in "${features[@]}"; do
		isOn "${f%%:*}" && on+=("${f%%:*}")
	done
	echo "Enabled features: ${on[*]:-none}"
}

excludes() {
	echo --exclude=.git/ --exclude=.gitignore --exclude=.DS_Store \
		--exclude=bootstrap.sh --exclude=README.md --exclude=tests/ \
		--exclude=.gitea/
	isOn gpg || echo --exclude=.gnupg/
}

configureGpg() {
	# GnuPG refuses to load configs from a directory with loose permissions
	chmod 700 ~/.gnupg
	chmod 600 ~/.gnupg/*.conf

	if [ "$(uname)" = "Darwin" ]; then
		for pinentry in "$(command -v pinentry-mac)" /opt/homebrew/bin/pinentry-mac /usr/local/bin/pinentry-mac; do
			if [ -x "$pinentry" ]; then
				echo "pinentry-program $pinentry" >> ~/.gnupg/gpg-agent.conf
				break
			fi
		done
	fi
}

doIt() {
	if [ -d .git ]; then
		git pull origin main
	fi

	writeFeatures
	showFeatures

	rsync $(excludes) -avh --no-perms . ~

	isOn gpg && configureGpg

	# Install or update the pure zsh prompt
	if command -v zsh > /dev/null 2>&1; then
		if [ -d "$HOME/.zsh/pure/.git" ]; then
			git -C "$HOME/.zsh/pure" pull --quiet
		else
			git clone --quiet https://github.com/sindresorhus/pure.git "$HOME/.zsh/pure"
		fi
	fi
}

[ "$selected" -eq 1 ] && selectFromFlags

if [ "$dryrun" -eq 1 ]; then
	showFeatures
	echo "Dry run: these files would be copied to $HOME"
	rsync $(excludes) -avhn --no-perms . ~
	exit 0
fi

if [ "$force" -eq 0 ]; then
	read -r -p "This may overwrite existing files in your home directory. Are you sure? (y/n) " -n 1
	echo ""
	[[ $REPLY =~ ^[Yy]$ ]] || exit 0
	[ "$selected" -eq 0 ] && askFeatures
fi

doIt
