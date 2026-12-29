# Developer Setup

Sets up a developer workstation at Ariadne on macOS and Linux: dotfiles with
[chezmoi](https://chezmoi.io), CLI tools with
[Devbox](https://www.jetify.com/devbox), Mac apps with Homebrew, and SSH keys
through the 1Password SSH agent.

## Setup

1. Run the bootstrap:

   ```bash
   sh -c "$(curl -fsLS get.chezmoi.io)" -- -b ~/.local/bin init --apply https://github.com/modell-aachen/dev-setup.git
   ```

   It installs chezmoi to `~/.local/bin`, clones this repo, installs Devbox,
   the CLI tools and (on macOS) Homebrew with the company apps, and writes
   the dotfiles.
2. Enter your first name.
3. Enter your last name.
4. Enter your email address. The default is `first.last@ariadne.io`.
5. Enter the URL of your personal dotfiles repo.
   1. Have a personal repo? Enter its SSH URL, for example
      `git@gitlab.com:<you>/dotfiles-personal.git`, or the absolute path of a
      local repo. The bootstrap then also applies your dotfiles and installs
      your tool lists.
   2. With an SSH URL, the clone runs after the SSH setup in step 7. A failed
      clone prints a NOTE. The next `chezmoi apply` tries again.
   3. No personal repo? Leave the URL empty.
6. `chezmoi init` asks which teams you belong to, as a checkbox picker.
   Toggle a team with space or `x`, submit with Enter. Submit with nothing
   toggled for none. While `teams/teams.yaml` is empty there is no question.
   See [teams/README.md](teams/README.md).
7. Follow the SSH setup at the end of the bootstrap. It opens 1Password,
   names the settings to enable, creates and uploads missing keys, and logs
   in to `glab` and `gh`. A GitHub account is required, because the GitHub
   setup is mandatory. Press Ctrl-D at a prompt to skip the SSH setup. The next
   apply asks again. Run `chezmoi setup ssh` to repeat it. The 1Password
   settings in [docs/ssh-agent.md](docs/ssh-agent.md) decide how often you
   approve a key. Then, if needed:
   1. Run `az login`.
   2. Launch OrbStack once.
   3. On Linux, log out or reboot after the Docker installation.
8. Add a personal repo later (optional): set its URL in
   `~/.config/chezmoi/chezmoi.toml`, then apply.

   ```toml
   [data]
       personal_repo_url = "git@gitlab.com:<you>/dotfiles-personal.git"
   ```

   ```bash
   chezmoi apply
   ```

   A local repo needs its absolute path, since git does not expand `~`. To
   create a new personal repo, see [docs/customizing.md](docs/customizing.md).
9. Stay up to date: `chezmoi update` pulls this repo and applies it. The same
   run pulls your personal repo and installs changed tool lists.
   `chezmoi setup update` upgrades the installed tools.
   `chezmoi setup teams` changes your team selection. See
   [teams/README.md](teams/README.md).

## Further reading

1. [docs/chezmoi-tutorial.md](docs/chezmoi-tutorial.md): everyday chezmoi.
   Staying up to date, and files that other tools changed.
2. [docs/customizing.md](docs/customizing.md): your personal repo. How to
   create it, what goes where, use cases, how changes are applied.
3. [docs/contributing.md](docs/contributing.md): changing the company setup
   for everyone, including the repo layout and `lint.sh`.
4. [docs/migration.md](docs/migration.md): `/orgavision-migration:machine` and
   `/orgavision-migration:repo` guide both migrations. It covers switching a
   machine from the old setup (`_init.sh` and `stuff/`), and converting a
   project's `.orgavision.dev` script to Devbox.
5. [docs/ssh-agent.md](docs/ssh-agent.md): SSH keys in 1Password. The settings
   that decide how often 1Password asks you to approve a key.
6. [chezmoi documentation](https://www.chezmoi.io/).
