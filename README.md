# Overview
This dotfile repository contains configuration for the following tools:

- Bash
- ZSH (with the [pure](https://github.com/sindresorhus/pure) prompt)
- tmux
- git
- gnupg
- screen

The canonical copy lives on a self-hosted Gitea instance; a Gitea push mirror
(repo Settings → Repository → Mirror Settings) syncs every push to
[GitHub](https://github.com/brutalgg/dotfiles).

# Installation
**Warning:** Use these dotfiles at your own risk. These will overwrite some
operating system default settings.

## Git and bootstrap

You can clone the repository wherever you want. The bootstrapper script will
pull in the latest version, copy the files to your home folder, and install
(or update) the pure zsh prompt.

```bash
git clone https://github.com/brutalgg/dotfiles.git && cd dotfiles
./bootstrap.sh
```

The script asks before overwriting anything, then asks Y/N (default N) about
each optional feature (see [`~/.features`](#features--opt-in-features)).
Run `./bootstrap.sh --help` for all options; the common ones:

| Flag | Effect |
| --- | --- |
| `-f`, `--force` | Don't prompt; keep the current feature settings |
| `-n`, `--dry-run` | Preview which files would be overwritten; change nothing |
| `-w`, `--with gpg,sops` | Enable exactly these features, without asking |
| `--all` / `--none` | Enable / disable every feature, without asking |

Unattended install with GnuPG only:

```bash
./bootstrap.sh --force --with gpg
```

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
DOTFILES_GPG=1   # sync ~/.gnupg, start gpg-agent, use it as the SSH agent
DOTFILES_SOPS=1  # sops-enc / sops-dec helpers (key: $SOPS_AGE_KEY_FILE)
DOTFILES_AGENTS=1  # *-clean commands for coding-agent data (below)
```

With `DOTFILES_GPG=1` on macOS, `bootstrap.sh` points gpg-agent at
`pinentry-mac` if it is installed; on Linux the system default pinentry is
used. To change features, re-run `bootstrap.sh` rather than editing
`~/.features` by hand: it also decides whether `~/.gnupg` is synced.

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

## `~/.extra` — everything else
Sourced *last* by both bash and zsh. Use it for aliases, exports, and
settings you don't want to commit (work tooling, secrets, one-off hosts):

```bash
export SOPS_AGE_KEY_FILE="$HOME/.sops/key.txt"
alias vpn="sudo wg-quick up wg0"
```

## Git identity
`.gitconfig` includes `~/.gitconfig-user` for repos under `~/code/`.
`.gitconfig-work` is a template — fill in the placeholders and enable the
commented `includeIf` block in `.gitconfig` on work machines.
