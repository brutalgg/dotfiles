#!/usr/bin/env bash
# End-to-end checks on macOS, run in a throwaway $HOME with a clean
# environment; the real home directory is never touched. Uses the system
# /bin/bash (3.2), zsh and rsync. GnuPG agent checks are skipped when gpg
# isn't installed.
set -u
[ "$(uname)" = Darwin ] || { echo "macOS only (use tests/container.sh on Linux)" >&2; exit 1; }

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
T=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-macos.XXXXXX")" && pwd -P)
H=$T/home
BIN=$T/bin   # the only non-system tools the shells can see
mkdir -p "$H" "$BIN" "$T/fake"
rsync -a --exclude .git "$SRC/" "$T/dotfiles/"
for tool in gpg gpgconf gpg-agent gpg-connect-agent pcregrep; do
	p=$(command -v "$tool") && ln -s "$p" "$BIN/$tool"
done
havegpg=0
[ -e "$BIN/gpgconf" ] && havegpg=1

run() {
	env -i HOME="$H" PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin" TERM=xterm-256color \
		USER="$USER" LOGNAME="$USER" SHELL=/bin/zsh TMPDIR="$T" "$@"
}
cleanup() {
	[ "$havegpg" -eq 1 ] && run gpgconf --kill all > /dev/null 2>&1
	rm -rf "$T"
}
trap cleanup EXIT

boot() { run /bin/bash "$T/dotfiles/bootstrap.sh" "$@"; }
iboot() { printf "$1" | boot > /dev/null 2>&1; }
sh_i() { run "$1" -i -c "$2"; }   # interactive bash/zsh with the installed dotfiles
noise='no job control in this shell'
quiet_start() {
	local err
	err=$(sh_i "$1" true 2>&1 > /dev/null | grep -v "$noise")
	[ -z "$err" ] || { echo "$err"; return 1; }
}
has() { grep -qx "$1" "$H/.features"; }
gitcfg() { mkdir -p "$H/$1" && git -C "$H/$1" init -q && run git -C "$H/$1" config "user.$2"; }
agentcfg() { mkdir -p "$H/$1" && git -C "$H/$1" init -q && run env GIT_CONFIG_GLOBAL="$H/.gitconfig-agent" git -C "$H/$1" config "$2"; }
mode() { stat -f %Lp "$1"; }

pass=0 fail=0 skip=0 results=()
check() {
	local name=$1 out
	shift
	if out=$(eval "$1" 2>&1); then
		pass=$((pass+1)); results+=("PASS $name")
	else
		fail=$((fail+1)); results+=("FAIL $name -- $(echo "$out" | tail -3 | tr '\n' ' ')")
	fi
}
skipped() { skip=$((skip+1)); results+=("SKIP $1 -- $2"); }

echo "== macOS $(sw_vers -productVersion), $(/bin/bash --version | head -1), $(zsh --version), $(/usr/bin/rsync --version 2>&1 | head -1)"

# --- bootstrap with /bin/bash 3.2 and the system rsync ---
check "help lists features"          'boot --help | grep -q agents'
check "unknown feature rejected"     '! boot -f --with nope'
printf 'gitdir: /nowhere\n' > "$T/dotfiles/.git"   # a linked worktree's .git is a file
check "worktree .git not copied"     '! boot -n --none | grep -qx "\.git"'
rm "$T/dotfiles/.git"
check "dry run writes nothing"       'boot -n --all | grep -q "Enabled features: gpg sops agents" && [ ! -e "$H/.features" ] && [ ! -e "$H/.aliases" ]'
# CI runners use umask 000; the install must still work under it
run /bin/bash -c "umask 000; exec /bin/bash '$T/dotfiles/bootstrap.sh' -f --none" > "$T/b1.log" 2>&1
check "--force --none installs"      '[ -f "$H/.aliases" ] && [ -f "$H/.zshrc" ] && [ -f "$H/.bashrc" ] || cat "$T/b1.log"'
check "Gitea MCP credential lookup" 'sh "$T/dotfiles/tests/gitea-mcp.sh" "$H/.local/bin/gitea-mcp-launcher"'
check "--none: no ~/.gnupg"          '[ ! -e "$H/.gnupg" ]'
check "repo-only files not copied"   'for f in tests .gitea defaults.conf README.md bootstrap.sh; do [ ! -e "$H/$f" ] || { echo "$f"; exit 1; }; done'
check "~/.zsh/pure not world-writable" '[ "$(mode "$H/.zsh/pure")" = 755 ] || { mode "$H/.zsh/pure"; false; }'
check "pure prompt loads"            'out=$(run zsh -fc "fpath+=(~/.zsh/pure); autoload -U promptinit; promptinit; autoload -Uz compinit; compinit -i; prompt pure" 2>&1); [ -z "$out" ] || { echo "$out"; false; }'

# --- shell startup, features off ---
check "bash -i starts clean"         'quiet_start /bin/bash'
check "zsh -i starts clean"          'quiet_start zsh'
check "bash login shell clean"       'err=$(run /bin/bash -l -i -c true 2>&1 >/dev/null | grep -v "$noise"); [ -z "$err" ] || { echo "$err"; false; }'
check "bash: stdout clean"           '[ -z "$(sh_i /bin/bash true 2>/dev/null)" ]'
printf '#!/bin/sh\necho FASTFETCH\n' > "$T/fake/fastfetch"
chmod +x "$T/fake/fastfetch"
ff() { env -i HOME="$H" PATH="$T/fake:/usr/bin:/bin" TERM=xterm "$@" 2>/dev/null; }
check "fastfetch: interactive only"  '[ -z "$(ff /bin/bash -c "source ~/.bashrc")" ] && ff /bin/bash -i -c true | grep -q FASTFETCH && ff zsh -i -c true | grep -q FASTFETCH'

# --- macOS aliases and functions ---
for sh in /bin/bash zsh; do
	n=${sh##*/}
	check "$n: ls uses BSD -G"        'sh_i $sh "alias ls; echo \$LSCOLORS" 2>/dev/null | grep -q -- -G && [ -n "$(sh_i $sh "echo \$LSCOLORS" 2>/dev/null)" ] && [ -z "$(sh_i $sh "echo \$LS_COLORS" 2>/dev/null)" ]'
	check "$n: la/lsd/ls work"        'sh_i $sh "cd $T && la && lsd && ls" > /dev/null 2>&1'
	check "$n: ips (ifconfig)"        'sh_i $sh ips 2>/dev/null | grep -qx 127.0.0.1'
	if [ -e "$BIN/pcregrep" ]; then
		check "$n: ifactive"          'sh_i $sh ifactive 2>/dev/null | grep -q "status: active"'
	else
		skipped "$n: ifactive" "pcregrep not installed"
	fi
	check "$n: egrep/fgrep no warn"   'out=$(sh_i $sh "echo x | egrep x; echo x | fgrep x" 2>&1 | grep -v "$noise"); [ "$out" = "$(printf "x\nx")" ] || { echo "$out"; false; }'
	check "$n: path alias"            'sh_i $sh path 2>/dev/null | grep -qx /usr/bin'
	check "$n: osascript aliases"     '[ "$(sh_i $sh "alias stfu pumpitup" 2>/dev/null | grep -c osascript)" = 2 ]'
	check "$n: no sops/agent fns (off)" '! sh_i $sh "type sops-enc || type claude-clean" > /dev/null 2>&1'
done
check "bash: defaults completion"    'sh_i /bin/bash "complete -p defaults" 2>/dev/null | grep -q NSGlobalDomain'
check "bash: fs / mkd (BSD du)"      'sh_i /bin/bash "fs /etc/hosts && mkd $T/m1/m2 && pwd" 2>/dev/null | grep -qx "$T/m1/m2"'

# --- features on: gpg (with a stand-in pinentry-mac), sops, agents ---
printf '#!/bin/sh\nexit 0\n' > "$BIN/pinentry-mac"
chmod +x "$BIN/pinentry-mac"
boot -f --all > "$T/b2.log" 2>&1
check "--all: features written"      'has DOTFILES_GPG=1 && has DOTFILES_SOPS=1 && has DOTFILES_AGENTS=1'
check "~/.gnupg 700, confs 600"      '[ "$(mode "$H/.gnupg")" = 700 ] && [ "$(mode "$H/.gnupg/gpg.conf")" = 600 ] && [ "$(mode "$H/.gnupg/gpg-agent.conf")" = 600 ]'
check "pinentry-mac configured"      'grep -qx "pinentry-program $BIN/pinentry-mac" "$H/.gnupg/gpg-agent.conf"'
boot -f > /dev/null 2>&1
check "re-run: one pinentry line"    '[ "$(grep -c "^pinentry-program" "$H/.gnupg/gpg-agent.conf")" = 1 ]'
for sh in /bin/bash zsh; do
	n=${sh##*/}
	check "$n: starts clean, all on"  'quiet_start $sh'
	check "$n: sops + agent fns"      'sh_i $sh "type sops-enc && type sops-dec && type agents-clean" > /dev/null 2>&1'
	if [ "$havegpg" -eq 1 ]; then
		check "$n: SSH_AUTH_SOCK=gpg" 'sh_i $sh "echo \$SSH_AUTH_SOCK" 2>/dev/null | grep -q S.gpg-agent.ssh'
		check "$n: gpg-agent running" 'sh_i $sh "gpg-connect-agent /bye" > /dev/null 2>&1'
	else
		skipped "$n: gpg-agent, SSH_AUTH_SOCK" "gpg not installed"
	fi
done

# --- interactive answers (bash 3.2 read) ---
iboot 'y\nn\ny\nn\n'
check "interactive answers"          'has DOTFILES_GPG=0 && has DOTFILES_SOPS=1 && has DOTFILES_AGENTS=0'
iboot 'y\n\n\n\n'
check "interactive Enter=current"    'has DOTFILES_GPG=0 && has DOTFILES_SOPS=1'
iboot 'y\nmaybe\nyes\nno\nN\n'
check "interactive yes/no, retry"    'has DOTFILES_GPG=1 && has DOTFILES_SOPS=0 && has DOTFILES_AGENTS=0'
iboot 'n\n'
check "interactive decline = noop"   'has DOTFILES_GPG=1'

# --- git identities ---
boot -f --none > /dev/null 2>&1
check "git: personal under ~/code"   '[ "$(gitcfg code/p email)" = brutal@ghostmail.xyz ] && [ "$(gitcfg code/p signingkey)" = 0x22ECF0F1E8AC67B7 ]'
check "git: no identity elsewhere"   '[ -z "$(gitcfg elsewhere email)" ]'
printf 'GIT_WORK_NAME="Jane Doe"\nGIT_WORK_EMAIL=jane@corp.example\n' > "$T/work.conf"
boot -f --git-work '~/code/work' --defaults "$T/work.conf" > /dev/null 2>&1
check "git: nested work wins"        '[ "$(gitcfg code/work/w email)" = jane@corp.example ] && [ "$(gitcfg code/work/w signingkey)" = jane@corp.example ] && [ "$(gitcfg code/p email)" = brutal@ghostmail.xyz ]'
boot -f --no-git-personal > /dev/null 2>&1
check "git: --no-git-personal"       '[ -z "$(gitcfg code/p email)" ] && [ "$(gitcfg code/work/w email)" = jane@corp.example ]'
iboot 'y\nn\nn\nn\ny\n~/src/\nMe Two\nme2@example.org\n-\nn\n'
check "git: interactive answers"     '[ "$(gitcfg src/r email)" = me2@example.org ] && [ -z "$(gitcfg code/work/w2 email)" ]'
check "git: commit needs identity"   '! run git -C "$H/elsewhere" commit --allow-empty -qm x'
check "git: whoami without identity" 'run git -C "$H/elsewhere" whoami | grep -q "^no identity"'

# --- coding-agent identities (defaults.conf: personal-agent under ~/Documents/code/) ---
boot -f --git-personal '~/Documents/code' --git-work '~/Documents/code/work' --defaults "$T/work.conf" > /dev/null 2>&1
check "agent: identity under ~/Documents/code" '[ "$(agentcfg Documents/code/a user.email)" = coder@kanto.internal ] && [ "$(gitcfg Documents/code/a email)" = me2@example.org ]'
check "agent: none outside its dirs" '[ -z "$(agentcfg elsewhere user.email)" ]'
check "agent: human work dir closed" '[ -z "$(agentcfg Documents/code/work/a user.email)" ] && [ "$(gitcfg Documents/code/work/a email)" = jane@corp.example ]'
check "agent: commit refused outside" '! run env GIT_CONFIG_GLOBAL="$H/.gitconfig-agent" git -C "$H/elsewhere" commit --allow-empty -qm x'
printf 'GIT_WORK_AGENT_NAME=corp-bot\nGIT_WORK_AGENT_EMAIL=bot@corp.example\nGIT_WORK_AGENT_SIGNINGKEY="~/.ssh/bot"\n' > "$T/agent.conf"
mkdir -p "$H/.ssh" && ssh-keygen -q -t ed25519 -N "" -C bot -f "$H/.ssh/bot"
boot -f --git-work-agent '~/Documents/code/work' --defaults "$T/agent.conf" > /dev/null 2>&1
check "agent: work agent in work"    '[ "$(agentcfg Documents/code/work/a user.email)" = bot@corp.example ] && [ "$(gitcfg Documents/code/work/a email)" = jane@corp.example ]'
check "agent: SSH key, not inherited" '[ "$(agentcfg Documents/code/work/a gpg.format)" = ssh ] && [ "$(agentcfg Documents/code/a gpg.format)" = openpgp ]'
check "agent: signs only with a key"  '[ "$(agentcfg Documents/code/work/a commit.gpgsign)" = true ] && [ "$(agentcfg Documents/code/a commit.gpgsign)" = false ]'
check "agent: signed commit verifies" 'run env GIT_CONFIG_GLOBAL="$H/.gitconfig-agent" git -C "$H/Documents/code/work/a" commit -q --allow-empty -m signed && run env GIT_CONFIG_GLOBAL="$H/.gitconfig-agent" git -C "$H/Documents/code/work/a" verify-commit HEAD'
boot -f --no-git-work '--no-git-work-agent=~/Documents/code/work2' > /dev/null 2>&1
check "agent: off agent dir closed"  '[ -z "$(agentcfg Documents/code/work2/a user.email)" ] && [ "$(agentcfg Documents/code/b user.email)" = coder@kanto.internal ]'

# --- ~/.gitconfig-local ---
run git config -f "$H/.gitconfig-local" alias.localtest '!echo local'
run git config -f "$H/.gitconfig-local" user.email local@example.org
boot -f > /dev/null 2>&1
check "git: local config survives"   '[ "$(run git localtest)" = local ]'
check "git: identities beat local"   '[ "$(gitcfg Documents/code/a email)" = me2@example.org ]'
check "agent: local config, no user" '[ "$(run env GIT_CONFIG_GLOBAL="$H/.gitconfig-agent" git localtest)" = local ] && [ "$(agentcfg Documents/code/a user.email)" = coder@kanto.internal ] && [ -z "$(agentcfg elsewhere3 user.email)" ]'

# --- agent cleanup ---
boot -f --with agents > /dev/null 2>&1
seed() {
	mkdir -p "$H/.claude/projects/p/memory" "$H/.claude/skills" "$H/.codex/sessions" \
		"$H/.local/share/opencode/storage" "$H/.local/state/opencode" "$H/.pi/agent/sessions/a b"
	touch "$H/.claude/history.jsonl" "$H/.claude/settings.json" "$H/.codex/auth.json" \
		"$H/.codex/logs_2.sqlite" "$H/.codex/state_5.sqlite" "$H/.local/share/opencode/opencode.db" \
		"$H/.local/share/opencode/auth.json" "$H/.local/state/opencode/prompt-history.jsonl" \
		"$H/.pi/agent/auth.json"
}
gone='.claude/projects .claude/history.jsonl .codex/sessions .codex/logs_2.sqlite .local/share/opencode/opencode.db .local/state/opencode/prompt-history.jsonl .pi/agent/sessions'
kept='.claude/settings.json .claude/skills .codex/auth.json .codex/state_5.sqlite .local/share/opencode/auth.json .pi/agent/auth.json'
for sh in /bin/bash zsh; do
	n=${sh##*/}
	seed
	check "$n: decline deletes nothing" 'echo n | sh_i $sh claude-clean > /dev/null 2>&1; [ -d "$H/.claude/projects" ]'
	check "$n: agents-clean -y"         'sh_i $sh "agents-clean -y" > /dev/null 2>&1; for p in $gone; do [ ! -e "$H/$p" ] || { echo "left $p"; exit 1; }; done; for p in $kept; do [ -e "$H/$p" ] || { echo "lost $p"; exit 1; }; done'
done

echo
printf '%s\n' "${results[@]}"
echo "RESULT macos: $pass passed, $fail failed, $skip skipped"
[ "$fail" -eq 0 ]
