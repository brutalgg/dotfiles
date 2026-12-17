# Overview
This dotfile repository contains configuration for the following tools:

- Bash
- ZSH (with the [pure](https://github.com/sindresorhus/pure) prompt)
- tmux
- git
- screen
- gnupg, sops + age, and coding-agent cleanup commands, each
  [opt-in](#features--opt-in-features)

The same files work on macOS and Linux (tested on Debian 13, Fedora 45 and
Arch Linux).

The canonical copy lives on a self-hosted Gitea instance; a Gitea push mirror
(repo Settings → Repository → Mirror Settings) syncs every push to
[GitHub](https://github.com/brutalgg/dotfiles).

# Installation
**Warning:** Use these dotfiles at your own risk. These will overwrite some
operating system default settings.

## Requirements
`bash`, `git` and `rsync`. Optional: `zsh` (the pure prompt is only installed
when it is present), `gnupg` for the `gpg` feature, and `iproute2` on Linux
for the `ips`/`ifactive` aliases. On macOS, bash tab completion needs a
Homebrew bash 4+ with `bash-completion@2`.

## Git and bootstrap

You can clone the repository wherever you want. The bootstrapper script will
`git pull origin main` (when run from a git checkout), copy the files to your
home folder, and install (or update) the pure zsh prompt.

```bash
git clone https://github.com/brutalgg/dotfiles.git && cd dotfiles
./bootstrap.sh
```

The script asks before overwriting anything, then asks Y/N about each
optional feature (see [`~/.features`](#features--opt-in-features)) and each
[git identity](#git-identities). Each question defaults to the machine's
current setting, else to [`defaults.conf`](#defaultsconf--default-answers).
Run `./bootstrap.sh --help` for all options; the common ones:

| Flag | Effect |
| --- | --- |
| `-f`, `--force` | Don't prompt; keep the current feature settings |
| `-n`, `--dry-run` | Preview which files would be overwritten; change nothing |
| `-w`, `--with gpg,sops` | Enable exactly these features (`gpg`, `sops`, `agents`), without asking |
| `--all` / `--none` | Enable / disable every feature, without asking |
| `--git-ID DIR` | Use [git identity](#git-identities) `ID` (`personal`, `work`, `personal-agent`, `work-agent`) for repos under `DIR`, without asking |
| `--no-git-ID`, `--no-git-ID=DIR` | Don't set up that identity; for an agent identity, keep agents out of `DIR` |
| `--defaults FILE` | Default answers, layered over `defaults.conf` |

Unattended install with GnuPG only:

```bash
./bootstrap.sh --force --with gpg
```

Unattended work-machine install, with the work identity's details in a file
kept outside the repo:

```bash
cat > ~/work.conf <<'EOF'
GIT_WORK_NAME="Jane Doe"
GIT_WORK_EMAIL="jane@corp.example"
GIT_WORK_SIGNINGKEY="0xDEADBEEF"
EOF
./bootstrap.sh --force --git-work ~/code/work --defaults ~/work.conf
```

## `defaults.conf` — default answers
`defaults.conf` holds the default answer for every question bootstrap asks:
which features are on, and each git identity's directory, name, email and
signing key. It ships with this repo's owner's values (personal identity
under `~/code/`, personal-agent identity under `~/Documents/code/`, work
identities off). Edit it in a fork, or keep overrides in
another file and pass `--defaults FILE`; that file only needs the lines it
changes. Settings already on a machine (`~/.features`, `~/.gitconfig-*`)
take precedence, so a re-run keeps them.

## Upgrading from a version without `~/.features`
GnuPG used to be set up on every machine; it is now off unless you opt in.
On machines that use gpg-agent (for example as the SSH agent), re-run
bootstrap and enable it, or new shells will fall back to the system SSH
agent:

```bash
./bootstrap.sh --with gpg          # add ,sops / ,agents as needed
```

Turning a feature off stops it from loading and stops syncing its files; it
does not delete files already in `$HOME` (such as `~/.gnupg`).

A `[user]` block added to `~/.gitconfig` by hand is overwritten on the next
run; use the [git identities](#git-identities) instead.

The identity in an old `~/.gitconfig-user` becomes the personal identity's
default answers. Afterwards that file and any old `~/.gitconfig-work`
template are no longer used and can be deleted.

# Machine-specific customization
`bootstrap.sh` **copies** files into `$HOME`, so local edits to tracked files
are overwritten on the next run. Anything machine-specific belongs in one of
these untracked files instead:

## `~/.path` — PATH entries
Sourced *first* by both bash and zsh, before any feature detection. Example:

```bash
export PATH="/usr/local/bin:$PATH"
```

## `~/.features` — opt-in features
The dotfiles work on both macOS and Linux. Features that not every machine
needs are off by default. `bootstrap.sh` records your choices in
`~/.features`, which both shells source right after `~/.path`:

```bash
DOTFILES_GPG=1     # sync ~/.gnupg, start gpg-agent, use it as the SSH agent
DOTFILES_SOPS=1    # sops-enc / sops-dec helpers (below)
DOTFILES_AGENTS=1  # *-clean commands for coding-agent data (below)
```

With `DOTFILES_GPG=1` on macOS, `bootstrap.sh` points gpg-agent at
`pinentry-mac` if it is installed; on Linux the system default pinentry is
used. To change features, re-run `bootstrap.sh` rather than editing
`~/.features` by hand: it also decides whether `~/.gnupg` is synced.

### sops + age (`DOTFILES_SOPS=1`)
`sops-enc FILE` encrypts to the age public key found in
`$SOPS_AGE_KEY_FILE` (default `~/.sops/key.txt`; override it in `~/.extra`);
`sops-dec FILE` decrypts.

### Coding-agent cleanup (`DOTFILES_AGENTS=1`)
Each command lists what it will delete, with sizes, and asks first (`-y`
skips the question). Config, auth, skills and plugins are kept.

| Command | Deletes |
| --- | --- |
| `claude-clean` | `~/.claude/` `projects/` (sessions and memories), `sessions/`, `history.jsonl`, `file-history/`, `shell-snapshots/`, `session-env/`, `todos/`, `plans/`, `paste-cache/`, `debug/` |
| `codex-clean` | `~/.codex/` `sessions/`, `archived_sessions/`, `history.jsonl`, `session_index.jsonl`, `shell_snapshots/`, `log/`, `logs_*.sqlite`, `memories_*.sqlite` |
| `opencode-clean` | `~/.local/share/opencode/` `opencode.db`, `storage/`, `log/`, `snapshot/`; `~/.local/state/opencode/prompt-history*` |
| `pi-clean` | `~/.pi/agent/sessions/` |
| `agents-clean` | all of the above, asking for each agent |

`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, `XDG_DATA_HOME`/`XDG_STATE_HOME`,
`PI_CODING_AGENT_DIR` and `PI_CODING_AGENT_SESSION_DIR` are honored. Quit
the agent before cleaning it.

## Gitea MCP for coding agents

Use `~/.local/bin/gitea-mcp-launcher` with any client that starts a local
Model Context Protocol (MCP) server over standard input and output (stdio).
Bootstrap installs the launcher. Install `gitea-mcp-server` or `gitea-mcp`
separately and remove any shell startup commands that export
`GITEA_ACCESS_TOKEN`. The launcher reads the token only when a server
starts. Your credential store may prompt for approval at that point.

Set both `GITEA_HOST` and `GITEA_MCP_ACCOUNT` in each client's server
environment. Replace `https://gitea.example.org` with your trusted server
URL and `example-user` with the account name in your credential store.
Use a distinct account label for each server if you use multiple hosts.
The launcher checks both settings before accessing the credential store.

### Store the token

On macOS, create the item in your login keychain from a terminal. Enter
the token at the prompt.

```sh
security add-generic-password -s gitea-mcp -a example-user -l "Gitea MCP" -w
```

The launcher reads the token with `/usr/bin/security`. An item that
`security` created opens without a keychain prompt. An item created in
Keychain Access prompts twice on every server start: once because
`security` isn't in the item's partition list ("wants to use your
confidential information"), and once because it isn't in the item's
access list ("wants to access key"). To fix an existing item, run this in a
terminal and enter your login keychain password. It removes the first
prompt; choose **Always Allow** on the second to remove that one too.

```sh
security set-generic-password-partition-list -S apple-tool:,apple: \
  -s gitea-mcp -a example-user ~/Library/Keychains/login.keychain-db
```

Any process running as you can use `security`, so an item it can open
without a prompt is readable by every agent you run. That is acceptable for
an agent account's token, which those agents can already use through the
MCP server. Don't do it for your own credentials. Limit the token's scopes
to what the agent needs, and revoke it if it ever appears outside the
keychain.

On Linux, install `secret-tool` and run this command in a session with
an unlocked Secret Service provider. Enter the token at the prompt.

```sh
secret-tool store --label="Gitea MCP" service gitea-mcp account example-user
```

### Connect your agent

For Codex, replace the Gitea entry and its `env_vars` setting in
`~/.codex/config.toml` with the following configuration.

```toml
[mcp_servers.gitea]
command = "/bin/sh"
args = ["-c", 'exec "$HOME/.local/bin/gitea-mcp-launcher"']

[mcp_servers.gitea.env]
GITEA_HOST = "https://gitea.example.org"
GITEA_MCP_ACCOUNT = "example-user"
```

For [Claude Code](https://code.claude.com/docs/en/mcp),
[OpenCode](https://opencode.ai/docs/mcp-servers/) or
[Pi](https://github.com/badlogic/pi-mono/blob/main/packages/coding-agent/docs/mcp.md),
run the command for your client.

```sh
# Claude Code
claude mcp add --scope user --env GITEA_HOST=https://gitea.example.org GITEA_MCP_ACCOUNT=example-user \
  --transport stdio gitea -- "$HOME/.local/bin/gitea-mcp-launcher"

# OpenCode
opencode mcp add gitea --global --env GITEA_HOST=https://gitea.example.org \
  --env GITEA_MCP_ACCOUNT=example-user -- "$HOME/.local/bin/gitea-mcp-launcher"

# Pi
pi mcp add gitea --env GITEA_HOST=https://gitea.example.org \
  --env GITEA_MCP_ACCOUNT=example-user -- "$HOME/.local/bin/gitea-mcp-launcher"
```

For other stdio clients, use the absolute path to the launcher as the
command with no arguments and the same two environment variables.

Open a fresh terminal and check that it starts without a Gitea prompt.
Restart the client and ask it to call Gitea's `get_me` tool. Confirm it
returns the expected account.

## `~/.gitconfig-local` — git settings
`~/.gitconfig` is overwritten on every run, so commands that write to it
(`git config --global`, `git lfs install`) lose their changes on the next
bootstrap. Put this machine's git settings in `~/.gitconfig-local` instead.
`~/.gitconfig` includes it, and so does the
[agents' config](#coding-agent-identities). Identities don't belong here:
the identity files override it, and agents ignore its `user.*` settings.

```bash
git lfs install --skip-repo --file ~/.gitconfig-local
git config -f ~/.gitconfig-local --add safe.directory /work
```

## `~/.extra` — everything else
Sourced *last* by both bash and zsh. Use it for aliases, exports, and
settings you don't want to commit (work tooling, secrets, one-off hosts):

```bash
export SOPS_AGE_KEY_FILE="$HOME/keys/age.txt"
alias vpn="sudo wg-quick up wg0"
```

## Git identities
`.gitconfig` holds only shared settings and includes `~/.gitconfig-identities`,
which bootstrap writes. Bootstrap sets up a personal identity, a work
identity, both or neither, each applied with `includeIf` to repos under a
directory you choose:

| File | Contents |
| --- | --- |
| `~/.gitconfig-identities` | one `includeIf "gitdir/i:<dir>/"` block per identity |
| `~/.gitconfig-personal`, `~/.gitconfig-work` | `user.name`, `user.email`, `user.signingkey` |

The work identity wins when its directory is inside the personal one (for
example `~/code/work/` inside `~/code/`). An identity without a signing key
gets its email as `user.signingkey`, which GnuPG uses to pick the key, so
work commits never inherit the personal key. A signing key that is a path
(`~/.ssh/id_ed25519`) or a literal `ssh-…` key selects SSH signing
(`gpg.format = ssh`); anything else uses GnuPG. A path to a private key signs
without an SSH agent; a `.pub` path needs the key loaded in one. Bootstrap
lists every SSH signing key in `~/.gitconfig-allowed-signers`, so
`git log --show-signature` and `git verify-commit` check them locally. Re-run bootstrap to change an
identity. Hand edits to the `~/.gitconfig-<ID>` files are kept, because
bootstrap reads them back as the defaults.

`.gitconfig` sets `user.useConfigOnly`, so git refuses to commit in a repo
that no identity covers instead of inventing an address from your user and
host names. Run `git whoami` in a repo to see who would commit there and
which file set the email.

### Coding-agent identities
Coding agents commit under their own identities, `personal-agent` and
`work-agent`, each with its own directory, name, email and signing key. They
apply only to processes whose global git config is `~/.gitconfig-agent`,
which bootstrap writes:

| File | Contents |
| --- | --- |
| `~/.gitconfig-agent` | includes `~/.gitconfig`, clears its identity, then includes `~/.gitconfig-agent-identities` |
| `~/.gitconfig-agent-identities` | `includeIf` blocks for the agent identities, and for each human identity's directory, `~/.gitconfig-no-agent` |
| `~/.gitconfig-personal-agent`, `~/.gitconfig-work-agent` | `user.name`, `user.email`, `user.signingkey`, `gpg.format`, `commit.gpgsign`, `tag.gpgsign` |

Agents therefore never commit as you. In a repo outside every agent
identity's directory, git refuses to commit. A human identity's directory,
and an agent identity's directory while that identity is off, are closed to
agents unless the agent identity of the same kind covers them. With
`personal-agent` under `~/code/` and `work-agent` off with its directory
`~/code/work/`, agents can't commit under `~/code/work/`, with or without a
human work identity. Set that directory without turning the identity on with
`--no-git-work-agent=~/code/work`. A repo's own `user.*` settings (`git config --local`)
still apply to everyone.

Point each agent at the agent config with `GIT_CONFIG_GLOBAL` (git 2.32 or
later). Use an absolute path; neither client expands `~`.

```jsonc
// Claude Code: ~/.claude/settings.json
{ "env": { "GIT_CONFIG_GLOBAL": "/home/you/.gitconfig-agent" } }
```

```toml
# Codex: ~/.codex/config.toml
[shell_environment_policy]
set = { GIT_CONFIG_GLOBAL = "/home/you/.gitconfig-agent" }
```

Start other agents with the variable set, for example
`GIT_CONFIG_GLOBAL=~/.gitconfig-agent opencode`. Then ask the agent to run
`git whoami` in a repo and check the result.

An agent identity with a signing key signs every commit and tag; one
without a key signs nothing. Human identities never sign by default. To set
up signing for the personal agent:

```bash
ssh-keygen -t ed25519 -N "" -C coder@example.org -f ~/.ssh/coder_signing
git config -f ~/.gitconfig-personal-agent user.signingkey ~/.ssh/coder_signing
./bootstrap.sh --force     # reads the key back and turns signing on
```

The key has no passphrase because agents can't answer a prompt. Register
`~/.ssh/coder_signing.pub` on the agent's forge account; Gitea then marks the
agent's commits as verified. To give agents their own push credentials,
sign in to the forge as the agent's account in its credential store (for
example the macOS Keychain), and use that account for the
[Gitea MCP server](#gitea-mcp-for-coding-agents) too. Agents run as your
user, so these settings choose the identity; they don't stop an agent from
reading your keys.

# Testing
`tests/checks.sh` installs the dotfiles for a fresh user in a disposable
Linux container and checks bootstrap, both shells, the aliases and every
feature. Run it locally on Debian, Fedora and Arch (Apple `container` or
docker):

```bash
tests/container.sh                      # or: tests/container.sh fedora:latest
```

On a Mac, `tests/macos.sh` runs the macOS equivalents (system bash 3.2, zsh,
openrsync, BSD `ls`/`du`, `ifconfig`, pinentry-mac wiring) in a throwaway
`$HOME`, never touching your own. The gpg-agent checks are skipped when GnuPG
isn't installed, and `ifactive` when `pcregrep` isn't.

CI (`.gitea/workflows/test.yaml`) runs the same suite on every push to
`main` and on pull requests, except while the PR title starts with `WIP:`.
Removing the prefix starts a run. Jobs run on the runner labelled `default`,
which mounts its host's `/etc/ssl/certs` (trusting this Gitea's CA) into
each container; the workflow points git at that bundle.
