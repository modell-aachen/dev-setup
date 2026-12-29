#!/bin/sh
# Installs the Gradle init script that CI writes in ci-templates' .gradle-prepare, so local
# `check` runs fail on the same split dependency families as CI. The public repo holds no copy:
# this takes the heredoc body that writes platform-cohesion.init.gradle.kts in gradle-util.gitlab-ci.yml.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git clone -q --depth 1 git@gitlab.com:orgavision/core/ci-templates.git "$tmp/ci-templates"
start="platform-cohesion\.init\.gradle\.kts\" <<'KOTLIN'\$"
sed -n -e "/$start/,/^ *KOTLIN\$/{" -e '//!p' -e '}' "$tmp/ci-templates/gradle-util.gitlab-ci.yml" | sed 's/^      //' > "$tmp/script"
[ -s "$tmp/script" ] || { echo "ERROR: no init script found in ci-templates/gradle-util.gitlab-ci.yml" >&2; exit 1; }
mkdir -p "$HOME/.gradle/init.d"
mv "$tmp/script" "$HOME/.gradle/init.d/ov-core-backend.init.gradle.kts"
rm -f "$HOME/.gradle/init.d/platform-cohesion.init.gradle.kts"
