# Migrating from the old orgavision.dev setup

The workstation setup moved from an **imperative shell bootstrap** — `_init.sh`
orchestrating the scripts under `stuff/`, cloned to
`~/dev/dev/orgavision.dev/source` — to a **declarative** stack of
[chezmoi](https://chezmoi.io) (dotfiles) and
[Devbox](https://www.jetify.com/devbox) (tools). See the
[README](../README.md) for the new bootstrap, [customizing.md](customizing.md)
for your personal repo, and [contributing.md](contributing.md) for changes to
the company setup.

This guide answers two migration questions:

1. [My laptop was set up the old way — how do I switch it to the new setup?](#part-1-migrate-a-laptop-that-ran-the-old-setup)
2. [My repo still has an `.orgavision.dev` script — how do I move it to Devbox?](#part-2-convert-a-projects-orgavisiondev-script-to-devbox)

## Guided migration with Claude

Two Claude Code commands guide both migrations.

`chezmoi apply` installs Claude Code when it is missing. Before the migration, install it with `curl -fsSL https://claude.ai/install.sh | bash`.

1. `/orgavision-migration:machine [old-folder] [--branch <name>]` moves a workstation from `~/.orgavision.dev` to chezmoi, your personal repo and 1Password. Run it from any directory. [Part 1](#part-1-migrate-a-laptop-that-ran-the-old-setup) explains what it does and how to migrate by hand instead.
2. `/orgavision-migration:repo` converts the `.orgavision.dev` script of the current repo to `devbox.json`. Run it inside the repo to migrate. [Part 2](#part-2-convert-a-projects-orgavisiondev-script-to-devbox) explains what it does and how to migrate by hand instead.

Install the plugin once:

```
/plugin marketplace add modell-aachen/dev-setup
/plugin install orgavision-migration@orgavision-dev
```

Claude prints every command that changes something, and you run it. Claude itself runs only read-only checks. The `repo` command also writes `devbox.json` and `.envrc` after you agree.

---

## Manual migration

The two parts below describe the same migrations step by step, without Claude.

### Part 1: Migrate a laptop that ran the old setup

The good news: the new setup is **additive and non-destructive to your tools**.
Everything the old setup installed (Homebrew, Docker, the sdkman/jenv JDK, your
project clones) keeps working. Migration is mostly about (a) handing SSH over to
the 1Password agent, (b) letting chezmoi take ownership of a handful of dotfiles
without losing anything, and (c) cleaning up the old wiring.

#### What the old setup left on your machine

| Left behind | Location |
|---|---|
| The old repo checkout + bootstrap scripts | `~/dev/dev/orgavision.dev/source` |
| Project clones | `~/dev/<product>/<team>/<repo>/source` |
| User/config data (optionally OneDrive-symlinked) | `~/.orgavision.dev/`, `~/.orgavision.dev/.orgavision.dev.config` |
| A **generated** SSH key pair, added to GitLab | `~/.ssh/` |
| Git identity | `~/.gitconfig` |
| Maven / Nexus credentials | `~/.m2/settings.xml` |
| JDK via sdkman + jenv, plus shell-profile lines | `~/.sdkman`, `~/.jenv`, `~/.zshrc` / `~/.bashrc` |
| CLI/GUI tools | Homebrew, Docker, azure-cli, glab, IntelliJ, 1Password CLI |
| Auto-run hooks in project repos | `.git/hooks/post-checkout`, `.git/hooks/post-merge` |

#### What the new setup manages (and will overwrite)

chezmoi becomes the **owner** of these targets. On `chezmoi apply` it writes them
from the templates in this repo — replacing whatever is there today:

| Target | Rendered from | What it does now |
|---|---|---|
| `~/.gitconfig` | `home/dot_gitconfig.tmpl` | name/email (from the bootstrap prompt), `defaultBranch = main`, git-lfs filters |
| `~/.ssh/config` | `home/private_dot_ssh/private_config.tmpl` | points `IdentityAgent` at the **1Password SSH agent** socket, includes `~/.ssh/config.d/*` and OrbStack's config |
| `~/.ssh/known_hosts_company` | `home/private_dot_ssh/known_hosts_company` | pre-seeded host keys; `~/.ssh/known_hosts` stays yours and ssh writes new keys there |
| `~/.config/1Password/ssh/agent.toml` | `home/dot_config/1Password/ssh/agent.toml` | which 1Password vault the agent offers keys from |
| `~/.zshenv` | `home/dot_zshenv` | puts `~/.local/bin` + Devbox tools on PATH (zsh) |
| `~/.config/fish/conf.d/00-ariadne-path.fish` | same-named source | puts `~/.local/bin` + Devbox tools on PATH (fish) |

For **bash** the setup does *not* overwrite `~/.bashrc`; it appends a single
clearly-marked, idempotent block (see step 3).

The JDK stays unmanaged. `~/.m2/settings.xml` and your `~/dev` clones come
from the teams you pick (see [Teams](#teams)).

#### Teams

The apply asks which teams you belong to. `chezmoi setup teams` runs the prompt
again. Each team clones the repos in its `teams/<dir>/repos` file to
`~/dev/<path>/source` (QwikiContrib goes to `~/qwiki-repos/QwikiContrib`). After
the clone, follow the repo's own README or `devbox.json`.

The old `DEV_USER_PRODUCT` and `DEV_USER_TEAM` values map to these teams:

| Old product and team | Team id | Repos list |
|---|---|---|
| core, be | `ov-core-backend` | `teams/ov/core-backend/repos` |
| core, fe | `ov-core-frontend` | `teams/ov/core-frontend/repos` |
| im, be | `im-backend` | `teams/im/backend/repos` |
| im, fe | `im-frontend` | `teams/im/frontend/repos` |

3 more teams are hidden from the prompt and come in through other teams:

| Team id | Repos list | What it adds |
|---|---|---|
| `ov-nexus` | none | `~/.m2/settings.xml` and the 2 Nexus keys in `~/.gradle/gradle.properties`, from 1Password |
| `ov-devstack` | `teams/ov/devstack/repos` | the Orgavision dev stack repo |
| `ariadne-devstack` | `teams/ariadne/devstack/repos` | kubectl, helm, kubie, sops, yq (k3d on Linux) and `REPOS_DIRECTORY` |

`ov-core-backend` also writes `~/.gradle/init.d/ov-core-backend.init.gradle.kts`,
removes the old `~/.gradle/init.d/platform-cohesion.init.gradle.kts` and installs
the Claude plugin `core-be` from the `orgavision` marketplace.

#### Prepare

##### 1. Switch SSH over to the 1Password agent

The old setup generated a key pair in `~/.ssh` and had you paste the public key
into GitLab. The new `~/.ssh/config` instead routes all SSH auth through the
**1Password SSH agent**, so your key lives in 1Password, not as a file on disk.

Before you apply:

1. Install and sign in to the **1Password desktop app**, then enable the agent:
   **Settings → Developer → SSH agent**.
2. Put your SSH key into 1Password — either **import your existing** `~/.ssh/id_*`
   key (create an *SSH Key* item and paste the private key), or generate a fresh
   one in 1Password.
3. The apply runs `chezmoi setup ssh` at its end. Rerun it any time. It checks
   the agent, tests GitLab and GitHub, and creates, uploads and logs in whatever
   is missing. If you imported the same key the old setup used, GitLab already
   has it.
4. `agent.toml` offers keys from the vault named **`Employee`**, the built-in
   vault of every member of the `modac.1password.eu` account. Put your SSH key
   there. The file is company-managed, so a personal repo cannot override it.
5. The settings in [ssh-agent.md](ssh-agent.md) decide how often 1Password
   asks you to approve a key.

> You can keep the old `~/.ssh/id_*` files around; with the agent configured they
> are simply no longer consulted. Delete them once you are confident the agent
> works.

##### 2. Preview before you apply — never overwrite blind

`chezmoi apply` overwrites the managed dotfiles above **without asking**. So do
*not* bootstrap with `--apply` on a machine that already has these files. Split
the two steps and inspect the diff in between:

```bash
# Clone the source and answer the name/email/personal-repo prompts,
# but DO NOT apply yet:
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init https://github.com/modell-aachen/dev-setup.git

# See exactly what would change on THIS machine:
chezmoi diff
```

Read the diff for `~/.gitconfig` and `~/.ssh/config`. If you have hand-made
additions there (extra git aliases, per-host SSH entries, signing config), copy
them somewhere safe now — the templates only reproduce the lines shown above.
Shared additions belong back in this repo ([contributing.md](contributing.md));
personal ones belong in your personal repo ([customizing.md](customizing.md)).

##### 3. PATH is wired up for you (no manual step)

The company repo puts `~/.local/bin` (where `devbox`/`chezmoi` and your own
scripts live), Homebrew and the Devbox global tools on the `PATH` for **bash,
zsh and fish** automatically. After `chezmoi apply`, open a new shell and
`devbox`, `git`, `glab`, `az`, `jq` & co. are there.

| Shell | Managed file | Mechanism |
|---|---|---|
| zsh | `home/dot_zshenv` → `~/.zshenv` | prepends Homebrew, the Devbox tools and `~/.local/bin`; runs `eval "$(devbox global shellenv --init-hook)"` in interactive shells |
| fish | `home/dot_config/fish/conf.d/00-ariadne-path.fish` | `fish_add_path`; interactive shells export `SHELL` as the fish path, so devbox prints fish syntax, and source `devbox global shellenv --init-hook` |
| bash | `home/run_onchange_ensure-bash-path.sh.tmpl` | maintains a marked, idempotent block in `~/.bashrc` |

Three mechanisms, one reason: zsh (`.zshenv`) and fish (`conf.d`) have a config
layer below the interactive rc file, so the company repo owns a file there
without colliding with the personal repo (which owns `.zshrc` / `config.fish`).
bash has no such layer and `~/.bashrc` is personal territory, so the company
repo appends a guarded block instead.

One bash caveat: the personal apply runs after the company apply. If your
personal repo fully manages `~/.bashrc`, it overwrites the block. Add these two
lines to your personal `.bashrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
eval "$(devbox global shellenv --init-hook)"
```

zsh and fish are unaffected.

##### 4. What you do *not* need to touch

- **`~/dev` project clones** stay where they are. A team clones only the repos
  it lists and skips a path that already exists.
- **`~/.m2/settings.xml`** (Maven/Nexus) comes from the `ov-nexus` team. Its
  apply rewrites the file from 1Password.
- **The JDK** (sdkman/jenv) is not managed yet; keep the sdkman/jenv lines in
  your shell rc so your builds keep finding Java.

#### Run the migration

After the preparation above:

```bash
chezmoi apply            # writes the dotfiles + installs Devbox/Homebrew tools
```

On the first apply chezmoi also runs the install scripts: it installs Devbox and
the company tools from `devbox.json`, and on macOS installs Homebrew + the casks
from the `Brewfile`. If you gave a personal-repo URL, finish that in a second
`chezmoi apply` after the SSH agent is up (see the README and customizing.md).

Verify:

```bash
chezmoi managed          # the files chezmoi now owns
git config user.email    # comes from the template now
ssh -T git@gitlab.com    # authenticates via the 1Password agent
devbox global list       # company tools present
```

#### Clean up the old setup

Once the new setup works, remove the old wiring so nothing runs the dead scripts:

1. **Remove the old per-repo git hooks.** The old setup installed
   `post-checkout` / `post-merge` hooks in project repos that call
   `~/dev/dev/orgavision.dev/source/stuff/run-repo-script.sh`. Once that checkout
   is gone those hooks fail on every checkout/merge. In each affected repo:

   ```bash
   rm -f .git/hooks/post-checkout .git/hooks/post-merge
   ```

   (Their replacement — automatic per-project setup — is
   [Part 2](#part-2-convert-a-projects-orgavisiondev-script-to-devbox).)

2. **Strip old shell-profile lines you no longer want** — e.g. old `PATH`
   prepends the bootstrap added. Keep the sdkman/jenv lines for now (see above).

3. **Delete the old checkout and config dir** once you are confident. First
   check the checkout for local work. Both commands print nothing when there is
   none. The first also lists ignored files (`!!`), which `rm -rf` deletes too:

   ```bash
   git -C ~/dev/dev/orgavision.dev/source status --short --ignored
   git -C ~/dev/dev/orgavision.dev/source log --branches --not --remotes --oneline
   ```

   Then delete the checkout only. Its parent `~/dev/dev/orgavision.dev` can
   hold worktrees and other clones:

   ```bash
   rm -rf ~/dev/dev/orgavision.dev/source
   rm -rf ~/.orgavision.dev            # or the OneDrive-linked target
   ```

   > If `~/.orgavision.dev` is a symlink into OneDrive, delete the link and, if you
   > want, the folder inside OneDrive too — nothing in the new setup reads it.
   > Keep the OneDrive folder while another machine of yours still uses the
   > old setup: every machine links to the same folder.
   > `readlink ~/.orgavision.dev` prints the target. The old setup used
   > `$OneDriveCommercial`, else the last existing one of
   > `~/OneDrive - Modell Aachen GmbH`, `~/OneDrive - Q.Vision` and
   > `~/OneDrive - Ariadne`. Without any of those it used `~/OneDrive` (default
   > folder of the Linux OneDrive client abraunegg), but only if
   > `~/OneDrive/.orgavision.dev` already existed.

#### Cloning projects the new way

`project.sh <path>` replaces
`~/dev/dev/orgavision.dev/source/stuff/project.sh <path>`. The setup installs it
as `~/.local/bin/project.sh` (source: `home/dot_local/bin/executable_project.sh`),
so it is on `PATH`:

```bash
project.sh issue-management/backend
```

1. No clone at `~/dev/<path>/source` yet: it runs
   `git clone git@gitlab.com:orgavision/<path> ~/dev/<path>/source`. A folder
   there without `.git` is moved aside to `source-<random>` first.
2. A clone exists: it runs `git pull` when the clone is on `main` or `master`.
3. It writes the last path segment (`backend`) to `.idea/.name`, so IntelliJ
   shows that name and not `source`.

The team repos files use it for every line without a target.

An interactive `git` function (bash, zsh, fish) also rewrites the destination
of `git clone` when you pass none:

| You type | It runs |
|---|---|
| `git clone git@gitlab.com:orgavision/issue-management/backend.git` | `git clone … ~/dev/issue-management/backend/source` |
| `git clone https://github.com/keycloak/keycloak.git` | `git clone … ~/dev/external/keycloak` |
| `git clone <url> some-dir` | unchanged, you set the destination |

Rules: a repo under the `orgavision/` group goes to `~/dev/<path>/source`;
anything else goes to `~/dev/external/<repo-name>`. Only `git clone` with a real
remote URL and no explicit destination is touched. Every other `git` command,
and non-interactive git (scripts, IDEs), runs untouched.

The logic lives in `~/.local/bin/orgavision-clone-target` (source:
`home/dot_local/bin/executable_orgavision-clone-target`). The per-shell `git`
functions (in `~/.zshenv`, the `~/.bashrc` block, and
`home/dot_config/fish/conf.d/10-orgavision-git.fish`) call it. To bypass the
shim, use `command git clone …` or pass your own destination.

Not carried over from the old `project.sh`: running a repo's `.orgavision.dev`
script (see [Part 2](#part-2-convert-a-projects-orgavisiondev-script-to-devbox)).

---

### Part 2: Convert a project's `.orgavision.dev` script to Devbox

#### How the old script worked

Some repos carry a `.orgavision.dev` script in their root for project-specific
setup. It was a bash script that the old setup **sourced** via
`stuff/run-repo-script.sh` — automatically through the `post-checkout` /
`post-merge` git hooks (or manually with `run-repo-script.sh --force`). It ran
with `REPO_DIR`, `DATA_DIR` and `TOOLS_DIR` exported and typically installed a
JDK/tool and did some setup:

```bash
#!/bin/bash
# .orgavision.dev — old per-project setup, re-run on every checkout/merge
source "$HOME/dev/dev/orgavision.dev/source/stuff/_utilities.sh"

installLatestJdk 21                 # project needs JDK 21
npm ci                              # install JS dependencies
[ -f .env ] || cp config/dev.env .env
```

#### The Devbox equivalent

Devbox gives each project its own **isolated environment** declared in a
`devbox.json` at the repo root. Tools go in `packages`; imperative setup goes in
the `init_hook` (runs when the environment activates); repeatable tasks become
named `scripts`. You enter the environment with `devbox shell` and run a task
with `devbox run <name>`.

Create it and add packages:

```bash
devbox init                         # writes devbox.json
devbox add nodejs@latest            # or edit the "packages" array by hand
```

Find exact package names with `devbox search <name>` or on
[nixhub.io](https://www.nixhub.io) — some nixpkgs names differ from the tool name.

#### What maps to what

| Old `.orgavision.dev` | New `devbox.json` |
|---|---|
| Tool installs (`installLatestJdk`, `brew install …`) | entries in `packages` |
| Setup that must run before you can work | `shell.init_hook` (runs on activation) |
| A named task you invoke on demand | `shell.scripts` → `devbox run <name>` |
| `REPO_DIR` / the project directory | the working directory when the env is active (the folder holding `devbox.json`) |
| Auto-run via `post-checkout` / `post-merge` hooks | direnv auto-activation (see below) |
| `run-repo-script.sh --force` | just re-enter: `devbox shell` |

#### Before → after

The `.orgavision.dev` above becomes:

```json
{
  "$schema": "https://raw.githubusercontent.com/jetify-com/devbox/main/.schema/devbox.schema.json",
  "packages": [
    "temurin-bin-21@latest",
    "nodejs@latest"
  ],
  "shell": {
    "init_hook": [
      "npm ci",
      "[ -f .env ] || cp config/dev.env .env"
    ],
    "scripts": {
      "build": ["./gradlew build"]
    }
  }
}
```

Use it:

```bash
devbox shell          # enter the env: JDK 21 + Node on PATH, init_hook has run
devbox run build      # run the "build" script
```

Commit `devbox.json` (and `devbox.lock`, which Devbox generates for reproducible
versions) to the repo so everyone gets the same environment.

#### Optional: auto-activate on `cd` (replacing the git hooks)

The old hooks re-ran setup automatically on checkout/merge. The Devbox-native
equivalent is [direnv](https://direnv.net): it activates the environment the
moment you `cd` into the repo — no `devbox shell` needed.

```bash
devbox generate direnv    # writes/updates .envrc for this project
direnv allow              # approve it once (direnv must be installed)
```

Commit the generated `.envrc`. From then on, entering the directory activates the
tools and runs the `init_hook`; leaving it deactivates them. (direnv is not part
of the company `devbox.json`; install it via `devbox global add direnv` or
Homebrew if you want this.)

#### Clean up

Once `devbox.json` works, drop the old mechanism from the repo:

```bash
git rm .orgavision.dev
rm -f .git/hooks/post-checkout .git/hooks/post-merge
```
