# Managed by the orgavision.dev company repo (chezmoi). Personal fish config
# belongs in your personal repo's config.fish; this conf.d drop-in only wires
# up PATH so the base setup works without a personal repo.

# Homebrew (macOS).
test -x /opt/homebrew/bin/brew; and /opt/homebrew/bin/brew shellenv fish | source

# Devbox global tools for every fish, IDEs and scripts included. The
# interactive block below adds the rest of `devbox global shellenv`.
fish_add_path -g $HOME/.local/share/devbox/global/default/.devbox/nix/profile/default/bin

# ~/.local/bin — where chezmoi, devbox and your own scripts live.
# -g keeps it session-scoped (no lingering universal fish_user_paths state).
test -d $HOME/.local/bin; and fish_add_path -g $HOME/.local/bin

# Devbox global tools and the init hooks of the Devbox global plugins
# (interactive only). devbox prints fish syntax only when SHELL names fish; a
# fish started from zsh or bash inherits their SHELL. The export also reaches
# refresh-global and `devbox shell`; tmux needs the absolute path. The PATH
# entry comes first: status fish-path names the Homebrew Cellar, which
# `brew upgrade fish` deletes. This file sorts before the personal conf.d
# files, so they see the Devbox tools.
if status is-interactive; and command -q devbox
    set -gx SHELL (command -s fish; or status fish-path)
    devbox global shellenv --init-hook 2>/dev/null | source
end
