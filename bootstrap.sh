#!/usr/bin/env bash

invokedFrom=$PWD
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

# Opt-in features as "name:description". Each maps to DOTFILES_<NAME>=1 in
# ~/.features, which both shells source at startup.
features=(
	"gpg:GnuPG config, gpg-agent, and gpg-agent as the SSH agent"
	"sops:sops-enc / sops-dec helpers for sops + age"
	"agents:commands to clean coding-agent sessions, history and memories"
)

# Git identities, each applied to repos under its own directory. Work comes
# after personal so its includeIf wins when its directory is inside the
# personal one. The -agent identities apply only to processes whose global
# config is ~/.gitconfig-agent (GIT_CONFIG_GLOBAL), such as coding agents.
gitIds=(personal work personal-agent work-agent)

usage() {
	cat <<-EOF
	usage: $0 [options]

	  -f, --force          don't ask before overwriting files or for features
	  -n, --dry-run        show what would be copied; change nothing
	  -w, --with FEATURES  enable only these features (comma-separated,
	                       repeatable); skips the feature questions
	      --all            enable every feature
	      --none           disable every feature
	      --git-ID DIR     use git identity ID for repos under DIR; skips its
	                       questions (name/email/key: see --defaults)
	      --no-git-ID[=DIR]
	                       don't set up git identity ID; for an -agent
	                       identity, DIR stays closed to agents
	      --defaults FILE  default answers, layered over ./defaults.conf
	  -h, --help           show this help

	Features:
	EOF
	for f in "${features[@]}"; do
		printf '  %-8s %s\n' "${f%%:*}" "${f#*:}"
	done
	cat <<-EOF

	Git identities (ID): ${gitIds[*]}

	Without flags, you are asked about each feature and git identity. Each
	question defaults to this machine's current setting, else defaults.conf.
	With --force or --dry-run, those settings are used without asking.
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

# gitVar ID FIELD -> name of the variable holding that setting
gitVar() {
	local id
	id=$(echo "$1" | tr '[:lower:]-' '[:upper:]_')
	case "$2" in
		on) echo "DOTFILES_GIT_${id}" ;;
		dir) echo "DOTFILES_GIT_${id}_DIR" ;;
		*) echo "GIT_${id}_$(echo "$2" | tr '[:lower:]' '[:upper:]')" ;;
	esac
}

gitGet() {
	local var
	var=$(gitVar "$1" "$2")
	echo "${!var:-}"
}

gitSet() {
	printf -v "$(gitVar "$1" "$2")" '%s' "$3"
}

gitOn() {
	[ "$(gitGet "$1" on)" = 1 ]
}

isGitId() {
	local id
	for id in "${gitIds[@]}"; do
		[ "$id" = "$1" ] && return 0
	done
	return 1
}

tildify() {
	case "$1" in "$HOME"/*) echo "~/${1#"$HOME"/}" ;; *) echo "$1" ;; esac
}

untildify() {
	case "$1" in "~/"*) echo "$HOME/${1#"~/"}" ;; *) echo "$1" ;; esac
}

force=0
dryrun=0
defaultsFiles=(defaults.conf)
gitFlagged=" "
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
		--no-git-*=*)
			id=${1%%=*}
			id=${id#--no-git-}
			isGitId "$id" || { usage >&2; exit 1; }
			gitSet "$id" flagOn 0
			gitSet "$id" flagDir "${1#*=}"
			gitFlagged+="$id " ;;
		--no-git-*)
			id=${1#--no-git-}
			isGitId "$id" || { usage >&2; exit 1; }
			gitSet "$id" flagOn 0
			gitFlagged+="$id " ;;
		--git-*)
			id=${1#--git-}
			isGitId "$id" && [ -n "${2:-}" ] || { usage >&2; exit 1; }
			gitSet "$id" flagOn 1
			gitSet "$id" flagDir "$2"
			gitFlagged+="$id "
			shift ;;
		--defaults)
			[ -n "$2" ] || { usage >&2; exit 1; }
			case "$2" in /*) file=$2 ;; *) file=$invokedFrom/$2 ;; esac
			[ -r "$file" ] || { echo "cannot read defaults file: $2" >&2; exit 1; }
			defaultsFiles+=("$file")
			shift ;;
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

# Precedence, lowest first: defaults files, this machine's ~/.features and
# identity files, then flags and answers.
for f in "${defaultsFiles[@]}"; do
	source "$f"
done
[ -r ~/.features ] && source ~/.features

# Old installs kept the personal identity in ~/.gitconfig-user and a
# placeholder template in ~/.gitconfig-work.
for id in "${gitIds[@]}"; do
	file=~/.gitconfig-$id
	[ "$id" = personal ] && [ ! -f "$file" ] && file=~/.gitconfig-user
	[ -f "$file" ] || continue
	for field in name email signingkey; do
		value=$(git config -f "$file" "user.$field")
		case "$value" in ""|"{"*"}") ;; *) gitSet "$id" "$field" "$value" ;; esac
	done
	[ "$(gitGet "$id" signingkey)" = "$(gitGet "$id" email)" ] && gitSet "$id" signingkey ""
done

for id in $gitFlagged; do
	gitSet "$id" on "$(gitGet "$id" flagOn)"
	[ -n "$(gitGet "$id" flagDir)" ] && gitSet "$id" dir "$(untildify "$(gitGet "$id" flagDir)")"
done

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

# askYesNo QUESTION CURRENT: prints 1 or 0; Enter (or end of input) keeps
# CURRENT. Whole-line reads, so "y<Enter>" can't spill into the next question.
askYesNo() {
	local hint answer
	if [ "$2" = 1 ]; then hint="[Y/n]"; else hint="[y/N]"; fi
	while :; do
		if ! read -r -p "$1 $hint " answer; then
			echo "" >&2
			echo "$2"
			return
		fi
		case "$answer" in
			"") echo "$2"; return ;;
			[Yy]|[Yy][Ee][Ss]) echo 1; return ;;
			[Nn]|[Nn][Oo]) echo 0; return ;;
			*) echo "  please answer y or n" >&2 ;;
		esac
	done
}

askFeatures() {
	local f name
	echo "Choose optional features:"
	for f in "${features[@]}"; do
		name=${f%%:*}
		setFeature "$name" "$(askYesNo "  ${name}: ${f#*:}?" "$(isOn "$name" && echo 1 || echo 0)")"
	done
}

# askValue ID FIELD LABEL REQUIRED: Enter keeps the shown value, "-" clears it
askValue() {
	local current shown
	while :; do
		current=$(gitGet "$1" "$2")
		shown=$current
		[ "$2" = dir ] && shown=$(tildify "$current")
		if ! read -r -p "    $3 [${shown}]: "; then
			echo ""
			[ "$4" = 1 ] && [ -z "$current" ] && { echo "no answer for required $3" >&2; exit 1; }
			break
		fi
		case "$REPLY" in
			"") ;;
			-) gitSet "$1" "$2" "" ;;
			*) [ "$2" = dir ] && REPLY=$(untildify "$REPLY"); gitSet "$1" "$2" "$REPLY" ;;
		esac
		[ "$4" = 1 ] && [ -z "$(gitGet "$1" "$2")" ] && { echo "    required"; continue; }
		break
	done
}

askGit() {
	local id
	echo "Choose git identities:"
	for id in "${gitIds[@]}"; do
		case "$gitFlagged" in *" $id "*) continue ;; esac
		gitSet "$id" on "$(askYesNo "  ${id}: use a ${id} git identity?" "$(gitOn "$id" && echo 1 || echo 0)")"
		if ! gitOn "$id"; then
			case "$id" in *-agent) askValue "$id" dir "keep agents out of repos under (- for none)" 0 ;; esac
			continue
		fi
		askValue "$id" dir "for repos under" 1
		askValue "$id" name "name" 1
		askValue "$id" email "email" 1
		askValue "$id" signingkey "signing key (- for none)" 0
	done
}

checkGit() {
	local id
	for id in "${gitIds[@]}"; do
		gitOn "$id" || continue
		if [ -z "$(gitGet "$id" dir)" ] || [ -z "$(gitGet "$id" name)" ] || [ -z "$(gitGet "$id" email)" ]; then
			echo "git identity '$id' needs a directory, name and email: set $(gitVar "$id" dir), $(gitVar "$id" name) and $(gitVar "$id" email) in a --defaults file, or run interactively" >&2
			exit 1
		fi
	done
}

# includeIf ID FILE: include ~/.gitconfig-FILE in repos under ID's directory
includeIf() {
	local dir
	dir=$(gitGet "$1" dir)
	printf '[includeIf "gitdir/i:%s/"]\n\tpath = ~/.gitconfig-%s\n' "${dir%/}" "$2"
}

writeGit() {
	local id file key sign header="# Written by dotfiles bootstrap.sh; re-run it to change identities."
	{
		echo "$header"
		for id in personal work; do
			gitOn "$id" && includeIf "$id" "$id"
		done
	} > ~/.gitconfig-identities

	# A human identity's directory, and an agent identity's directory while
	# it is off, are closed to agents unless an agent identity of the same
	# kind reopens them, so an outer agent identity never applies to a
	# nested work directory.
	{
		echo "$header"
		for id in personal work; do
			gitOn "$id" && includeIf "$id" no-agent
			if gitOn "$id-agent"; then
				includeIf "$id-agent" "$id-agent"
			elif [ -n "$(gitGet "$id-agent" dir)" ]; then
				includeIf "$id-agent" no-agent
			fi
		done
	} > ~/.gitconfig-agent-identities

	printf '%s\n[user]\n\tname =\n\temail =\n\tsigningkey =\n' "$header" > ~/.gitconfig-no-agent
	cat > ~/.gitconfig-agent <<-EOF
	$header
	# Global git config for coding agents: set GIT_CONFIG_GLOBAL to this file.
	# Shared settings come from ~/.gitconfig; its identity is cleared so agents
	# commit only as an -agent identity, and nowhere else.
	[include]
	  path = ~/.gitconfig
	[user]
	  name =
	  email =
	  signingkey =
	  useConfigOnly = true
	[include]
	  path = ~/.gitconfig-agent-identities
	EOF

	for id in "${gitIds[@]}"; do
		gitOn "$id" || continue
		file=~/.gitconfig-$id
		rm -f "$file"
		git config -f "$file" user.name "$(gitGet "$id" name)"
		git config -f "$file" user.email "$(gitGet "$id" email)"
		# Without a key, select by email (GnuPG's default) so a nested identity
		# can't inherit the outer identity's key
		key=$(untildify "$(gitGet "$id" signingkey)")
		git config -f "$file" user.signingkey "${key:-$(gitGet "$id" email)}"
		# Always set, so a nested identity can't inherit the outer settings
		if isSshKey "$key"; then
			git config -f "$file" gpg.format ssh
			git config -f "$file" gpg.ssh.allowedSignersFile "$HOME/.gitconfig-allowed-signers"
		else
			git config -f "$file" gpg.format openpgp
		fi
		# Agents can't answer a passphrase prompt, so only they sign by default
		case "$id" in
			*-agent)
				sign=false
				[ -n "$key" ] && sign=true
				git config -f "$file" commit.gpgsign "$sign"
				git config -f "$file" tag.gpgsign "$sign" ;;
		esac
	done

	writeAllowedSigners
}

isSshKey() {
	case "$1" in ssh-*|key::*|/*|"~/"*) return 0 ;; esac
	return 1
}

# ~/.gitconfig-allowed-signers lets git verify SSH signatures locally
# (git log --show-signature, git verify-commit)
writeAllowedSigners() {
	local id key pub
	{
		echo "# Written by dotfiles bootstrap.sh from the identities' SSH signing keys."
		for id in "${gitIds[@]}"; do
			gitOn "$id" || continue
			key=$(untildify "$(gitGet "$id" signingkey)")
			isSshKey "$key" || continue
			case "$key" in
				key::*) pub=${key#key::} ;;
				/*.pub) pub=$(cat "$key" 2>/dev/null) ;;
				/*) pub=$(cat "$key.pub" 2>/dev/null) ;;
				*) pub=$key ;;
			esac
			if [ -z "$pub" ]; then
				echo "warning: no public key for $id signing key $key; its signatures won't verify locally" >&2
				continue
			fi
			printf '%s namespaces="git" %s\n' "$(gitGet "$id" email)" "$(echo "$pub" | awk '{print $1, $2}')"
		done
	} > ~/.gitconfig-allowed-signers
}

writeFeatures() {
	local f id
	{
		echo "# Written by dotfiles bootstrap.sh; re-run it to change."
		for f in "${features[@]}"; do
			echo "$(featureVar "${f%%:*}")=$(isOn "${f%%:*}" && echo 1 || echo 0)"
		done
		for id in "${gitIds[@]}"; do
			echo "$(gitVar "$id" on)=$(gitOn "$id" && echo 1 || echo 0)"
			printf '%s=%q\n' "$(gitVar "$id" dir)" "$(gitGet "$id" dir)"
		done
	} > ~/.features
}

showFeatures() {
	local f id on=() ids=()
	for f in "${features[@]}"; do
		isOn "${f%%:*}" && on+=("${f%%:*}")
	done
	echo "Enabled features: ${on[*]:-none}"
	for id in "${gitIds[@]}"; do
		if gitOn "$id"; then
			ids+=("$id: $(gitGet "$id" email) under $(tildify "$(gitGet "$id" dir)")")
		elif [ "${id%-agent}" != "$id" ] && [ -n "$(gitGet "$id" dir)" ]; then
			ids+=("$id: off; agents can't commit under $(tildify "$(gitGet "$id" dir)")")
		fi
	done
	if [ ${#ids[@]} -eq 0 ]; then
		echo "Git identities: none"
	else
		echo "Git identities:"
		printf '  %s\n' "${ids[@]}"
	fi
}

excludes() {
	echo --exclude=.git --exclude=.gitignore --exclude=.DS_Store \
		--exclude=bootstrap.sh --exclude=README.md --exclude=tests/ \
		--exclude=.gitea/ --exclude=defaults.conf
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
	writeGit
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
		# compinit -i drops group/world-writable dirs from fpath, which breaks
		# the prompt when the clone was made under a permissive umask
		chmod -R go-w "$HOME/.zsh"
	fi
}

[ "$selected" -eq 1 ] && selectFromFlags

checkGit

if [ "$dryrun" -eq 1 ]; then
	showFeatures
	echo "Dry run: these files would be copied to $HOME"
	rsync $(excludes) -avhn --no-perms . ~
	exit 0
fi

if [ "$force" -eq 0 ]; then
	[ "$(askYesNo "This may overwrite existing files in your home directory. Are you sure?" 0)" = 1 ] || exit 0
	[ "$selected" -eq 0 ] && askFeatures
	askGit
	checkGit
fi

doIt
