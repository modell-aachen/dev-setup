# Teams

A team adds its own dotfiles, Devbox packages and Homebrew apps on top of the
company setup. Developers pick their teams once. `chezmoi apply` then applies
them. Add a team here without touching `home/`.

## Layout

One directory per team, anywhere under `teams/`:

```
teams/
  teams.yaml            mapping: id to directory and requires
  <dir>/
    home/               chezmoi source, applied to ~ (optional)
    plugin.json         Devbox plugin with the team's packages (optional)
    Brewfile            macOS apps, run with brew bundle (optional)
    repos               git repos to clone, one per line (optional)
    README.md           what the team adds (optional)
```

## Mapping

`teams/teams.yaml` is the only list of teams. The key is the team id and must
match `^[a-z0-9-]+$`.

```yaml
teams:
  base:  {dir: base}
  alpha: {dir: grp/alpha, requires: [base]}
```

1. `dir`: path relative to `teams/`. It must exist and stay inside `teams/`.
2. `requires`: ids of other teams. Picking `alpha` also applies `base`.
   Cycles are fine, the closure ends.
3. `hidden`: `true` marks a technical team. The Teams prompt does not offer it
   and a pick of it is dropped. It is applied only when a team requires it,
   so CI fails a hidden team that no visible team reaches through `requires`.
   Default `false`.
4. The committed file maps 7 teams. `ov-devstack`, `ov-nexus` and
   `ariadne-devstack` are hidden. The prompt offers the other 4:
   `ov-core-backend`, `ov-core-frontend`, `im-backend` and `im-frontend`.
   With `teams: {}`, nothing is asked and nothing is applied.

## Selection

1. `chezmoi init` asks the prompt `Teams` and stores the picks in
   `~/.config/chezmoi/chezmoi.toml` under `[data] teams`.
2. `chezmoi setup teams` asks again and runs `chezmoi apply` itself. It reads
   `teams/teams.yaml` from the chezmoi checkout (`chezmoi source-path`). A
   team added in another clone shows up only after it is merged and
   `chezmoi update` ran.
3. A picked id that left the mapping prints a NOTE and is skipped.
   Hidden ids are not choices: the prompt does not list them and a stored
   pick of one is dropped on the next prompt.
4. Deselecting a team removes only its Devbox packages, because its
   plugin include goes on the next apply. Its dotfiles and Homebrew entries
   stay on the machine.

## What `chezmoi apply` does per team

Required teams are applied first. A team comes after every team it requires,
ties by id, and a cycle keeps id order.

1. Applies `teams/<dir>/home` with its own state file
   `~/.config/chezmoi/chezmoistate-team-<id>.boltdb`.
2. Includes `teams/<dir>/plugin.json` in the global `devbox.json`.
3. Runs `brew bundle` on macOS for `teams/<dir>/Brewfile` when its hash changed.
4. Clones the repos in `teams/<dir>/repos` when the file changed. A target
   that already exists is skipped. A line without a target runs
   `~/.local/bin/project.sh <path>`, which clones to `~/dev/<path>/source` and
   writes `.idea/.name` (skipped when `.idea` or `.idea/.name` in the clone
   is a symlink). A failed clone fails the team and the next apply
   retries it. For a GitHub https URL the error says to run `gh auth login`.
5. Prints a `Teams:` line when the list changed. A failed team prints an
   ERROR naming it and the apply exits 1.

## Repos

`teams/<dir>/repos` lists git repos, one per line: `<url> [<target>]`.

```
# comment
git@gitlab.com:orgavision/a.git
https://github.com/modell-aachen/QwikiContrib.git ~/qwiki-repos/QwikiContrib
```

1. `url`: `git@<host>:<path>` or `https://github.com/<path>`.
2. `target`: optional, must start with `~/` and contain no `..` segment.
3. A line without a target needs a `git@gitlab.com:orgavision/<path>` URL
   (`.git` optional) and no segment of `<path>` may start with `.`. The clone
   step runs `project.sh <path>` for it, which clones to `~/dev/<path>/source`.
4. Lines starting with `#` and blank lines are ignored.
5. A URL may appear once per file. CI fails on a bad URL, a bad target,
   a line without a target whose URL is not under `git@gitlab.com:orgavision/`
   or has a path segment starting with `.`,
   a third field and a duplicate URL, and names the line number.

## Drop-ins

A team must not own the shared config files. Each tool reads one directory
that the company setup includes, and the team adds one file there. The file
name is exact: the team id plus the extension. One file per team and tool.

| Tool | Path in `teams/<dir>/home` | Target on the machine |
| --- | --- | --- |
| zsh and bash | `dot_config/shell/conf.d/<id>.sh` | `~/.config/shell/conf.d/<id>.sh` |
| fish | `dot_config/fish/conf.d/<id>.fish` | `~/.config/fish/conf.d/<id>.fish` |
| ssh | `private_dot_ssh/config.d/<id>` | `~/.ssh/config.d/<id>` |
| gradle | `dot_gradle/init.d/<id>.init.gradle.kts` | `~/.gradle/init.d/<id>.init.gradle.kts` |

The `private_` prefix is required for ssh. `dot_ssh` would set `~/.ssh` to
0755.

Forbidden targets, because a drop-in exists for each: `.zshenv`, `.zshrc`,
`.zprofile`, `.bashrc`, `.bash_profile`, `.profile`,
`.config/fish/config.fish`, `.ssh/config`, `.gradle/init.gradle`,
`.gradle/init.gradle.kts`, `.claude/settings.json`.

## Shell snippets

1. POSIX sh only. zsh and bash source the same file. fish does not.
2. Fast. Every new shell runs it.
3. silent: no output, so no-tty tools and scripts see nothing.
4. Brace every variable before a colon: `${VAR}:x`, never `$VAR:x`.
   The zsh loader sources snippets in sh emulation. Plain zsh reads
   `$VAR:a` as a path modifier, so braces keep a snippet correct when someone
   sources it by hand.
5. Tools come from `plugin.json`, not from a `PATH` edit. macOS `path_helper`
   reorders `PATH` in login shells.

## Devbox plugins

1. `plugin.json` holds only `name` and `packages`. `packages` is an array, or an
   object of package name to options such as `platforms`.
2. Packages only. Environment variables and shell settings go into drop-ins,
   because plugin `env` and `init_hook` reach neither fish nor non-interactive
   shells.

## Claude plugins

`~/.claude/settings.json` is one shared file, so a team cannot ship its own
copy. Install the team's plugins from a `run_onchange_` script in
`teams/<dir>/home`.

## Secrets

The repo will be public. Team directories hold no secrets. A template reads
them with `op` at apply time.

## What CI checks

`./check-teams.sh .` runs in `./lint.sh` and fails on:

1. An invalid id, an unknown `requires`, a missing `dir` or a `dir` outside
   `teams/`.
2. Two sources, from `home/` or any team, that write the same target. OS
   rules in `.chezmoiignore` do not hide a clash.
3. A drop-in with a wrong name, or a forbidden target.
   `exact_` or `remove_` in a source path and a `.chezmoiremove` file are
   not allowed at any depth, because they delete files outside the team's
   targets. `.chezmoiexternal*` and `.chezmoiroot` are not allowed either,
   because an external can write any target and skip these checks. A
   `dot_ssh` without `private_` is not allowed.
   A team source that `chezmoi managed` cannot read fails too.
   A `teams.yaml` entry with a wrong type (for example `requires: base`) fails.
4. A shell snippet in `.config/shell/conf.d` that fails `bash -n` or
   shellcheck (`-s sh`). Fish, ssh and gradle drop-ins get no syntax check.
5. A `plugin.json` without `name` or `packages`.

## Add a team

Example: team `data`, requires `base`.

1. Add it to `teams/teams.yaml`:

   ```yaml
   teams:
     base: {dir: base}
     data: {dir: data, requires: [base]}
   ```

2. Create the directory and one snippet:

   ```bash
   mkdir -p teams/data/home/dot_config/shell/conf.d
   printf 'export DATA_HOME="${HOME}/data"\n' \
     > teams/data/home/dot_config/shell/conf.d/data.sh
   ```

3. Add packages in `teams/data/plugin.json`:

   ```json
   {"name": "data", "packages": ["duckdb@latest"]}
   ```

4. Check: `./check-teams.sh .`
5. After the team is merged and `chezmoi update` ran, pick it with
   `chezmoi setup teams`. That also applies it.
