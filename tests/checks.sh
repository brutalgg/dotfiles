#!/usr/bin/env bash
# End-to-end checks for a fresh Linux install. Run as root in a disposable
# container (via tests/ci.sh): it creates a "tester" user and installs the
# dotfiles into that user's home.
set -u
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
pass=0 fail=0 results=()
ok()   { pass=$((pass+1)); results+=("PASS $1"); }
bad()  { fail=$((fail+1)); results+=("FAIL $1${2:+ -- $2}"); }
noise='cannot set terminal process group|no job control in this shell'
check(){ local name=$1; shift; if out=$("$@" 2>&1); then ok "$name"; else bad "$name" "$(echo "$out" | tail -3 | tr '\n' ' ')"; fi; }

. /etc/os-release
echo "== $PRETTY_NAME, bash $BASH_VERSION, $(zsh --version)"

useradd -m -s /bin/bash tester 2>/dev/null
rsync -a --exclude .git "$SRC/" /home/tester/dotfiles/
chown -R tester: /home/tester
asuser() { su - tester -c "$1"; }; export -f asuser
H=/home/tester

# --- bootstrap ---
check "help lists features"        bash -c "asuser 'dotfiles/bootstrap.sh --help' | grep -q agents"
check "help lists identities"      bash -c "asuser 'dotfiles/bootstrap.sh --help' | grep -q work-agent"
check "unknown feature rejected"   bash -c "! asuser 'dotfiles/bootstrap.sh -f --with nope'"
check "dry run changes nothing"    bash -c "asuser 'dotfiles/bootstrap.sh -n --all' | grep -q 'Enabled features: gpg sops agents' && [ ! -e $H/.features ] && [ ! -e $H/.aliases ]"
check "worktree .git not copied"   bash -c "printf 'gitdir: /nowhere\\n' > $H/dotfiles/.git && ! asuser 'dotfiles/bootstrap.sh -n --none' | grep -qx '\\.git'; r=\$?; rm $H/dotfiles/.git; exit \$r"
check "--force --none installs"    bash -c "asuser 'dotfiles/bootstrap.sh -f --none' >/tmp/b1 2>&1 && [ -f $H/.aliases ] && [ -f $H/.zshrc ]"
check "Gitea MCP credential lookup" sh "$SRC/tests/gitea-mcp.sh" "$H/.local/bin/gitea-mcp-launcher"
check "--none: no ~/.gnupg"        test ! -e $H/.gnupg
check "--none: features all 0"     bash -c "! grep -qE '^DOTFILES_(GPG|SOPS|AGENTS)=1' $H/.features"
check "repo-only files not copied" bash -c "[ ! -e $H/tests ] && [ ! -e $H/.gitea ] && [ ! -e $H/README.md ] && [ ! -e $H/bootstrap.sh ]"
check "pure prompt loads"          bash -c "out=\$(asuser 'zsh -fc \"fpath+=(~/.zsh/pure); autoload -U promptinit; promptinit; autoload -Uz compinit; compinit -i; prompt pure\"' 2>&1); [ -z \"\$out\" ] || { echo \"\$out\"; ls -la $H/.zsh/pure; false; }"

# --- shell startup with no features: must be silent ---
check "bash: stdout clean (ssh)"  bash -c "[ -z \"\$(asuser 'bash -ic true' 2>/dev/null)\" ]"
check "bash -i starts clean"       bash -c "err=\$(asuser 'bash -ic true' 2>&1 >/dev/null | grep -vE \"$noise\"); [ -z \"\$err\" ] || { echo \"\$err\"; false; }"
check "zsh -i starts clean"        bash -c "err=\$(asuser 'zsh -ic true' 2>&1 >/dev/null | grep -vE \"$noise\"); [ -z \"\$err\" ] || { echo \"\$err\"; false; }"
check "LANG warning-free"          bash -c "err=\$(asuser 'bash -ic \"ls >/dev/null; perl -e 1 2>&1\"' 2>&1 | grep -i 'locale\|setlocale'); [ -z \"\$err\" ] || { echo \"\$err\"; false; }"

# --- aliases / functions (both shells) ---
for sh in bash zsh; do
  check "$sh: ips"                 bash -c "asuser '$sh -ic ips' 2>&1 | grep -qE '127\.0\.0\.1|::1'"
  check "$sh: ifactive"            bash -c "asuser '$sh -ic ifactive' 2>&1 | grep -q 'lo\|eth'"
  check "$sh: ls/la/lsd aliases"   bash -c "asuser '$sh -ic \"cd ~ && la && lsd && ls\"' >/dev/null"
  check "$sh: egrep/fgrep no warn" bash -c "out=\$(asuser '$sh -ic \"echo x | egrep x; echo x | fgrep x\"' 2>&1 | grep -vE \"$noise\"); [ \"\$out\" = \"\$(printf 'x\nx')\" ] || { echo \"\$out\"; false; }"
  check "$sh: path alias"          bash -c "asuser '$sh -ic path' | grep -q '^/usr/bin$'"
  check "$sh: no agent fns (off)"  bash -c "! asuser '$sh -ic \"type claude-clean\"' >/dev/null 2>&1"
  check "$sh: no sops fns (off)"   bash -c "! asuser '$sh -ic \"type sops-enc\"' >/dev/null 2>&1"
done
check "bash: fs / mkd functions"   bash -c "asuser 'bash -ic \"fs /etc/hostname && mkd /tmp/t1/t2 && pwd\"' | grep -q /tmp/t1/t2"
check "bash: tab completion loads" bash -c "asuser 'bash -ic \"declare -F _comp_load || declare -F _completion_loader\"' >/dev/null 2>&1"

# --- features on via flags ---
check "--with gpg,agents installs" bash -c "asuser 'dotfiles/bootstrap.sh -f --with gpg,agents' >/dev/null 2>&1"
check "features written"           bash -c "grep -qx DOTFILES_GPG=1 $H/.features && grep -qx DOTFILES_SOPS=0 $H/.features && grep -qx DOTFILES_AGENTS=1 $H/.features"
check "~/.gnupg synced, mode 700"  bash -c "[ \"\$(stat -c %a $H/.gnupg)\" = 700 ] && [ \"\$(stat -c %a $H/.gnupg/gpg.conf)\" = 600 ]"
check "no macOS pinentry on Linux" bash -c "! grep -q '^pinentry-program' $H/.gnupg/gpg-agent.conf"
for sh in bash zsh; do
  check "$sh: starts clean w/ gpg" bash -c "err=\$(asuser '$sh -ic true' 2>&1 >/dev/null | grep -vE \"$noise\"); [ -z \"\$err\" ] || { echo \"\$err\"; false; }"
  check "$sh: SSH_AUTH_SOCK=gpg"   bash -c "asuser '$sh -ic \"echo \\\$SSH_AUTH_SOCK\"' 2>/dev/null | grep -q 'S.gpg-agent.ssh'"
  check "$sh: gpg-agent running"   bash -c "asuser '$sh -ic \"gpg-connect-agent /bye\"' >/dev/null 2>&1"
done
check "--force keeps features"     bash -c "asuser 'dotfiles/bootstrap.sh -f' >/dev/null 2>&1 && grep -qx DOTFILES_GPG=1 $H/.features"

# --- interactive selection: confirm y, gpg n, sops y, agents n ---
check "interactive answers"        bash -c "printf 'y\nn\ny\nn\n' | su - tester -c 'dotfiles/bootstrap.sh' >/dev/null 2>&1 && grep -qx DOTFILES_GPG=0 $H/.features && grep -qx DOTFILES_SOPS=1 $H/.features && grep -qx DOTFILES_AGENTS=0 $H/.features"
check "interactive Enter=current"  bash -c "printf 'y\n\n\n\n' | su - tester -c 'dotfiles/bootstrap.sh' >/dev/null 2>&1 && grep -qx DOTFILES_SOPS=1 $H/.features && grep -qx DOTFILES_GPG=0 $H/.features"
check "interactive decline = noop" bash -c "printf 'n\n' | su - tester -c 'dotfiles/bootstrap.sh' >/dev/null 2>&1; grep -qx DOTFILES_SOPS=1 $H/.features"
for sh in bash zsh; do
  check "$sh: sops fns (on)"       bash -c "asuser '$sh -ic \"type sops-enc && type sops-dec\"' >/dev/null 2>&1"
  check "$sh: gpg off -> no agent" bash -c "! asuser '$sh -ic \"echo \\\$SSH_AUTH_SOCK\"' 2>/dev/null | grep -q gpg-agent"
done

check "interactive y+Enter, retry" bash -c "printf 'y\nmaybe\nyes\nno\nN\n' | su - tester -c 'dotfiles/bootstrap.sh' >/dev/null 2>&1 && grep -qx DOTFILES_GPG=1 $H/.features && grep -qx DOTFILES_SOPS=0 $H/.features && grep -qx DOTFILES_AGENTS=0 $H/.features"

# --- git identities (defaults.conf: personal under ~/code/, work off) ---
gitemail() { asuser "mkdir -p $1 && git -C $1 init -q && git -C $1 config user.$2"; }; export -f gitemail
asuser 'dotfiles/bootstrap.sh -f --none' >/dev/null 2>&1
check "git: personal under ~/code"   bash -c "[ \"\$(gitemail code/p email)\" = brutal@ghostmail.xyz ] && [ \"\$(gitemail code/p signingkey)\" = 0x22ECF0F1E8AC67B7 ]"
check "git: no identity elsewhere"   bash -c "[ -z \"\$(gitemail elsewhere email)\" ]"
printf 'GIT_WORK_NAME="Jane Doe"\nGIT_WORK_EMAIL=jane@corp.example\n' > /tmp/work.conf; chmod 644 /tmp/work.conf
check "git: work flag needs data"    bash -c "! asuser 'dotfiles/bootstrap.sh -n --git-work ~/w' >/dev/null 2>&1"
check "git: missing defaults file"   bash -c "! asuser 'dotfiles/bootstrap.sh -n --defaults nope.conf' >/dev/null 2>&1"
check "git: --git-work + --defaults" bash -c "asuser 'dotfiles/bootstrap.sh -f --git-work \"~/code/work\" --defaults /tmp/work.conf' >/dev/null 2>&1"
check "git: nested work wins"        bash -c "[ \"\$(gitemail code/work/w email)\" = jane@corp.example ] && [ \"\$(gitemail code/work/w name)\" = 'Jane Doe' ]"
check "git: work doesn't inherit key" bash -c "[ \"\$(gitemail code/work/w signingkey)\" = jane@corp.example ]"
check "git: personal unchanged"      bash -c "[ \"\$(gitemail code/p email)\" = brutal@ghostmail.xyz ]"
check "git: --force keeps both"      bash -c "asuser 'dotfiles/bootstrap.sh -f' >/dev/null 2>&1 && [ \"\$(gitemail code/work/w email)\" = jane@corp.example ] && [ \"\$(gitemail code/p email)\" = brutal@ghostmail.xyz ]"
check "git: --no-git-personal"       bash -c "asuser 'dotfiles/bootstrap.sh -f --no-git-personal' >/dev/null 2>&1 && [ -z \"\$(gitemail code/p email)\" ] && [ \"\$(gitemail code/work/w email)\" = jane@corp.example ]"
check "git: interactive answers"     bash -c "printf 'y\nn\nn\nn\ny\n~/src/\nMe Two\nme2@example.org\n-\nn\n' > /tmp/in; su - tester -c 'dotfiles/bootstrap.sh' < /tmp/in >/dev/null 2>&1 && [ \"\$(gitemail src/r email)\" = me2@example.org ] && [ -z \"\$(gitemail code/work/w2 email)\" ]"
check "git: commit needs identity"   bash -c "! asuser 'cd elsewhere && git commit --allow-empty -qm x' >/dev/null 2>&1"
check "git: whoami without identity" bash -c "asuser 'cd elsewhere && git whoami' | grep -q '^no identity'"

# --- coding-agent identities (defaults.conf: personal-agent under ~/Documents/code/) ---
agentcfg() { asuser "mkdir -p $1 && git -C $1 init -q && GIT_CONFIG_GLOBAL=\$HOME/.gitconfig-agent git -C $1 config $2"; }; export -f agentcfg
asuser 'dotfiles/bootstrap.sh -f --git-personal ~/Documents/code --git-work ~/Documents/code/work --defaults /tmp/work.conf' >/dev/null 2>&1
check "agent: identity under ~/Documents/code" bash -c "[ \"\$(agentcfg Documents/code/a user.email)\" = coder@kanto.internal ] && [ \"\$(gitemail Documents/code/a email)\" = me2@example.org ]"
check "agent: none outside its dirs" bash -c "[ -z \"\$(agentcfg elsewhere user.email)\" ]"
check "agent: human work dir closed" bash -c "[ -z \"\$(agentcfg Documents/code/work/a user.email)\" ] && [ \"\$(gitemail Documents/code/work/a email)\" = jane@corp.example ]"
check "agent: commit refused outside" bash -c "! asuser 'cd elsewhere && GIT_CONFIG_GLOBAL=\$HOME/.gitconfig-agent git commit --allow-empty -qm x' >/dev/null 2>&1"
printf 'GIT_WORK_AGENT_NAME=corp-bot\nGIT_WORK_AGENT_EMAIL=bot@corp.example\nGIT_WORK_AGENT_SIGNINGKEY="~/.ssh/bot"\n' > /tmp/agent.conf; chmod 644 /tmp/agent.conf
asuser 'mkdir -p ~/.ssh && echo "ssh-ed25519 AAAAfake bot" > ~/.ssh/bot.pub'
check "agent: --git-work-agent"      bash -c "asuser 'dotfiles/bootstrap.sh -f --git-work-agent ~/Documents/code/work --defaults /tmp/agent.conf' >/dev/null 2>&1"
check "agent: work agent in work"    bash -c "[ \"\$(agentcfg Documents/code/work/a user.email)\" = bot@corp.example ] && [ \"\$(gitemail Documents/code/work/a email)\" = jane@corp.example ]"
check "agent: SSH key, not inherited" bash -c "[ \"\$(agentcfg Documents/code/work/a gpg.format)\" = ssh ] && [ \"\$(agentcfg Documents/code/a gpg.format)\" = openpgp ]"
check "agent: signs only with a key"  bash -c "[ \"\$(agentcfg Documents/code/work/a commit.gpgsign)\" = true ] && [ \"\$(agentcfg Documents/code/a commit.gpgsign)\" = false ] && [ \"\$(agentcfg Documents/code/work/a user.signingkey)\" = $H/.ssh/bot ]"
check "agent: allowed signers"       grep -qx 'bot@corp.example namespaces="git" ssh-ed25519 AAAAfake' $H/.gitconfig-allowed-signers
check "agent: off agent dir closed"  bash -c "asuser 'dotfiles/bootstrap.sh -f --no-git-work --no-git-work-agent=~/Documents/code/work2' >/dev/null 2>&1 && [ -z \"\$(agentcfg Documents/code/work2/a user.email)\" ] && [ \"\$(agentcfg Documents/code/b user.email)\" = coder@kanto.internal ]"
check "git: unknown identity flag"   bash -c "! asuser 'dotfiles/bootstrap.sh -n --git-nope ~/x' >/dev/null 2>&1"

# --- ~/.gitconfig-local ---
asuser 'git config -f ~/.gitconfig-local alias.localtest "!echo local" && git config -f ~/.gitconfig-local user.email local@example.org'
asuser 'dotfiles/bootstrap.sh -f' >/dev/null 2>&1
check "git: local config survives"   bash -c "[ \"\$(asuser 'git localtest')\" = local ] && [ \"\$(asuser 'git config -f ~/.gitconfig-local alias.localtest')\" = '!echo local' ]"
check "git: identities beat local"   bash -c "[ \"\$(gitemail Documents/code/a email)\" = me2@example.org ]"
check "agent: local config, no user" bash -c "[ \"\$(asuser 'GIT_CONFIG_GLOBAL=\$HOME/.gitconfig-agent git localtest')\" = local ] && [ \"\$(agentcfg Documents/code/a user.email)\" = coder@kanto.internal ] && [ -z \"\$(agentcfg elsewhere3 user.email)\" ]"

# --- agent cleanup ---
asuser 'dotfiles/bootstrap.sh -f --with agents' >/dev/null 2>&1
seed='mkdir -p ~/.claude/projects/p/memory ~/.claude/skills ~/.codex/sessions ~/.local/share/opencode/storage ~/.local/state/opencode "$HOME/.pi/agent/sessions/a b";
touch ~/.claude/history.jsonl ~/.claude/settings.json ~/.codex/auth.json ~/.codex/config.toml ~/.codex/logs_2.sqlite ~/.codex/memories_1.sqlite ~/.codex/state_5.sqlite ~/.local/share/opencode/opencode.db ~/.local/share/opencode/auth.json ~/.local/state/opencode/prompt-history.jsonl ~/.pi/agent/auth.json'
keep='[ -f ~/.claude/settings.json ] && [ -d ~/.claude/skills ] && [ -f ~/.codex/auth.json ] && [ -f ~/.codex/config.toml ] && [ -f ~/.codex/state_5.sqlite ] && [ -f ~/.local/share/opencode/auth.json ] && [ -f ~/.pi/agent/auth.json ]'
gone='[ ! -e ~/.claude/projects ] && [ ! -e ~/.claude/history.jsonl ] && [ ! -e ~/.codex/sessions ] && [ ! -e ~/.codex/logs_2.sqlite ] && [ ! -e ~/.codex/memories_1.sqlite ] && [ ! -e ~/.local/share/opencode/opencode.db ] && [ ! -e ~/.local/share/opencode/storage ] && [ ! -e ~/.local/state/opencode/prompt-history.jsonl ] && [ ! -e ~/.pi/agent/sessions ]'
for sh in bash zsh; do
  asuser "$seed"
  check "$sh: decline deletes nothing" bash -c "echo n | su - tester -c '$sh -ic claude-clean' >/dev/null 2>&1; [ -d $H/.claude/projects ]"
  check "$sh: agents-clean -y"         bash -c "asuser '$sh -ic \"agents-clean -y\"' >/dev/null 2>&1 && asuser '$gone' && asuser '$keep'"
  check "$sh: re-run nothing to clean" bash -c "[ \$(asuser '$sh -ic \"agents-clean\"' 2>/dev/null | grep -c 'nothing to clean') = 4 ]"
done

echo
printf '%s\n' "${results[@]}"
echo "RESULT $ID: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
