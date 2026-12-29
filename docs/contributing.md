# Changing the company setup

A change in this repo reaches every Ariadne developer machine on the next
`chezmoi update`. Changes only you need belong in your personal repo, see
[customizing.md](customizing.md).

More on chezmoi itself is in the [chezmoi documentation](https://www.chezmoi.io/),
in particular [source state attributes](https://www.chezmoi.io/reference/source-state-attributes/)
(file name prefixes), [templating](https://www.chezmoi.io/user-guide/templating/)
and [scripts](https://www.chezmoi.io/user-guide/use-scripts-to-perform-actions/).

```mermaid
flowchart LR
  A[edit in home/] --> B[./lint.sh]
  B --> C[chezmoi diff / apply --dry-run]
  C --> D[MR]
  D --> E[chezmoi update on every machine]
```

## Repo layout

1. `home/`: the chezmoi source (selected by `.chezmoiroot`).
2. `devbox/plugin.json`: shared CLI tools, a Devbox plugin that
   `home/dot_local/share/devbox/global/default/modify_devbox.json` adds to the
   `include` list of `devbox.json`.
3. `home/dot_config/homebrew/Brewfile`: macOS casks.
4. `home/run_onchange_install-tools.sh.tmpl`: installs the company tools, with
   OS switches.
5. `home/run_after_install-personal-tools.sh.tmpl`: installs the personal tool
   lists when they change.
6. `home/dot_local/bin/executable_chezmoi-personal`: `chezmoi personal init`
   for new personal repos.
7. `home/dot_local/bin/executable_chezmoi-setup`: `chezmoi setup ssh` checks
   SSH access to GitLab and GitHub and fixes what is missing.
8. `home/run_after_00-ssh-access.sh.tmpl`: calls `chezmoi setup ssh
   --if-needed` after every apply.
9. `teams/`: team mappings, dotfiles, plugins and Brewfiles, see
   [teams/README.md](../teams/README.md).
10. `check-teams.sh`: validates `teams/`, called by `lint.sh`.
11. `lint.sh`: local and CI check of the templates, scripts and docs.

## Shared CLI tools (Devbox)

Cross-platform CLI tools go in the global Devbox configuration, not in the
Brewfile. Add the package to `packages` in `devbox/plugin.json`:

```json
{
  "name": "dev-setup",
  "version": "0.0.1",
  "packages": ["git@latest", "kubectl@latest"]
}
```

Find the exact name with `devbox search <name>` or on
[nixhub.io](https://www.nixhub.io). Some nixpkgs names differ from the tool
name (the 1Password CLI is `_1password-cli`).

`chezmoi apply` includes the plugin in
`~/.local/share/devbox/global/default/devbox.json` (`modify_devbox.json`):

1. It adds `path:<source>/devbox/plugin.json` to `include`, plus one
   `path:<source>/teams/<dir>/plugin.json` per selected team that has a
   `plugin.json`. Entries of a deselected team are removed on the next apply.
2. It removes the eight old company packages (`git@latest` and so on) from a
   `packages` array by exact match, so machines that merged them earlier lose the
   duplicates. A pinned `jq@1.7.1` of yours stays.
3. Your own packages, other `include` entries and keys (`env`, `env_from`,
   `op_secrets_tpl`) stay as they are.
4. The first merge rewrites the file with sorted keys and without comments
   (comments and trailing commas are accepted on input).
5. A `devbox.json` whose `packages` is an object is not changed.
6. A `devbox.json` that is not valid JSON stops `chezmoi apply` with an error at
   that file. Later entries in that run are not applied until you fix it.

Rollout is automatic. `home/run_onchange_install-tools.sh.tmpl` embeds a hash of
each plugin file in its header, so a changed plugin re-runs
`devbox global install` on every machine.

## Shared dotfiles

Managed files live under `home/` with chezmoi's naming conventions:

| Source name (in `home/`) | Target | Notes |
|---|---|---|
| `dot_gitconfig` | `~/.gitconfig` | `dot_` → leading `.` |
| `dot_config/starship.toml` | `~/.config/starship.toml` | directories nest as usual |
| `private_dot_ssh/private_config` | `~/.ssh/config` | `private_` → mode 0600/0700 |
| `dot_local/bin/executable_foo` | `~/.local/bin/foo` | `executable_` → mode 0755 (prefixes the file, not the dir) |
| `…anything.tmpl` | rendered as a Go template | see Templates |

To add an existing file from your machine:

```bash
chezmoi add ~/.config/starship.toml   # copies it into the source dir
chezmoi cd                            # jump into the source repo
git add -A && git commit && git push  # share it, open an MR
```

## Templates

Append `.tmpl` to the source name. Templates use the data prompted during
bootstrap (`.firstname`, `.lastname`, `.email`, `.personal_repo_url`) and
chezmoi built-ins (`.chezmoi.os`, `.chezmoi.arch`, `.chezmoi.homeDir`):

```
# home/dot_config/foo/config.tmpl
user = {{ .email }}
{{ if eq .chezmoi.os "darwin" -}}
socket = {{ .chezmoi.homeDir }}/Library/Caches/foo.sock
{{ else -}}
socket = /run/user/1000/foo.sock
{{ end -}}
```

OS-specific content always uses this switch. Working example:
`home/private_dot_ssh/private_config.tmpl` (the 1Password agent socket path
differs per OS). Preview without applying:

```bash
chezmoi cat ~/.config/foo/config
chezmoi diff
```

Prompt functions (`promptStringOnce` …) only work in
`home/.chezmoi.toml.tmpl`. For a new prompted value, add the prompt there and
consume it as data, see `home/run_after_apply-personal.sh.tmpl`.

## Setup scripts

Scripts live in `home/` and run during `chezmoi apply`:

1. `run_once_<name>.sh.tmpl` runs again only when its content changes, so use it for
   installers that never change. Example: `run_once_install-devbox.sh.tmpl`.
2. `run_onchange_<name>.sh.tmpl` re-runs when its rendered content changes. To
   re-run when another file changes, embed that file's hash in a header comment
   (paths are source-relative):

```bash
#!/bin/bash
# re-run when the Brewfile changes:
# Brewfile hash: {{ include "dot_config/homebrew/Brewfile" | sha256sum }}
set -eo pipefail
…
```

Keep scripts idempotent and guarded (`command -v`, `snap list`, marker files),
so a re-run is safe. Extend `run_onchange_install-tools.sh.tmpl` before adding
a script. It installs the company tools only. Personal tool lists are installed
by `run_after_install-personal-tools.sh.tmpl`.

macOS-only steps go in the `if [[ "$(uname)" == "Darwin" ]]` block of
`run_onchange_install-tools.sh.tmpl`, guarded:

```bash
# faster key repeat, applied once
if [[ "$(defaults read -g KeyRepeat 2>/dev/null)" != "2" ]]; then
  defaults write -g KeyRepeat -int 2
fi
```

Linux has no casks. Desktop apps and system packages go in the
`if [[ "$(uname)" == "Linux" ]]` block, with the existing guard patterns:

```bash
# snap package (see IntelliJ in the script)
if ! snap list slack >/dev/null 2>&1; then
  sudo snap install slack
fi

# apt package from a vendor repo (see Docker / 1Password in the script):
# 1. guard with command -v, 2. add keyring + sources.list.d entry,
# 3. apt-get update && apt-get install -y
```

Steps that need `sudo`, a reboot or a group change (like the Docker install)
stay in this script. Print a `NOTE:` for anything the user must do by hand.

## GUI apps on macOS

Add casks to `home/dot_config/homebrew/Brewfile`:

```ruby
cask "1password"
cask "orbstack"
cask "rectangle"        # new shared app
```

`brew bundle` skips installed casks. The tool script embeds the Brewfile hash,
so a change re-runs the bundle on all Macs. CLI tool: Devbox. GUI app: Brewfile,
and only if no Nix package exists or works.

## Secrets from 1Password (outlook)

Company templates with credentials (for example Nexus in `~/.m2/settings.xml`)
are not built yet. The mechanism works once the 1Password desktop app and CLI
are signed in:

```
# home/dot_m2/settings.xml.tmpl (example, not shipped)
<password>{{ onepasswordRead "op://Employee/Nexus/password" }}</password>
```

Secrets resolve at `chezmoi apply` and never enter the repo. Rendering then
requires a signed-in `op`. Today all templates render without 1Password.

## Before you push

```bash
./lint.sh                 # renders every template, validates JSON/TOML/known_hosts_company
chezmoi diff              # what would change on this machine
chezmoi apply --dry-run --verbose
```

CI runs `lint.sh` on every push. For script changes, a second `chezmoi apply`
must change nothing (idempotency).
