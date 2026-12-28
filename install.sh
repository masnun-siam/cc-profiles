#!/usr/bin/env bash
# Installs (or updates) cc-profile on macOS and Linux. No sudo.
#   curl -fsSL https://raw.githubusercontent.com/masnun-siam/cc-profiles/main/install.sh | bash
# CC_PROFILE_BIN_DIR   install directory (default ~/.local/bin)
# CC_PROFILES_REF      branch or tag to install (default main)
set -euo pipefail

die() { echo "cc-profiles: $1" >&2; exit 1; }

# Everything is in a function called on the last line, so a download cut off
# halfway runs nothing.
main() {
  local ref="${CC_PROFILES_REF:-main}"
  local url="${CC_PROFILES_URL:-https://raw.githubusercontent.com/masnun-siam/cc-profiles/$ref/bin/cc-profile}"
  local bin_dir="${CC_PROFILE_BIN_DIR:-$HOME/.local/bin}"
  local dest="$bin_dir/cc-profile" found rc
  # tmp must stay global: the EXIT trap runs after this function returns,
  # when a local would be unbound under set -u.
  tmp=""
  # Default rc file for the current shell/OS, or empty when none applies.
  default_rc() {
    case "${SHELL##*/}" in
      zsh) printf '%s\n' "$HOME/.zshrc";;
      bash) if [ "$(uname -s)" = Darwin ]; then printf '%s\n' "$HOME/.bash_profile"; else printf '%s\n' "$HOME/.bashrc"; fi;;
      *) printf '%s\n' "$HOME/.profile";;
    esac
  }

  case "$(uname -s)" in Darwin|Linux) ;; *) die "only macOS and Linux are supported";; esac
  command -v curl >/dev/null || die "curl is required"
  [ ! -d "$dest" ] || die "$dest is a directory"
  mkdir -p "$bin_dir"

  # Download next to the target, check it, then rename: a failed install never
  # breaks a working one, and an existing symlink is replaced, not written through.
  tmp=$(mktemp "$bin_dir/.cc-profile.XXXXXX")
  trap 'rm -f "$tmp"' EXIT
  curl -fsSL "$url" -o "$tmp" || die "download failed: $url"
  [ "$(head -n 1 "$tmp")" = "#!/usr/bin/env bash" ] && bash -n "$tmp" 2>/dev/null \
    || die "unexpected content from $url"
  chmod 755 "$tmp"
  mv -f "$tmp" "$dest"
  echo "Installed $dest"

  # Alias `aic` -> `cc-profile` in every shell profile already in use, so
  # `aic` works everywhere. Re-running updates an existing aic alias in place
  # instead of appending a second one.
  set_alias() {
    local file="$1" pattern="$2" line="$3"
    grep -Fxq "$line" "$file" 2>/dev/null && return 0
    if grep -Eq "$pattern" "$file" 2>/dev/null; then
      # Portable in-place replace of the first matching line (GNU and BSD
      # sed differ on -i). awk rewrites via a temp file, then renames.
      local tmpf; tmpf=$(mktemp "${file}.XXXXXX") || die "cannot create temp file for $file"
      awk -v pat="$pattern" -v repl="$line" '
        !done && $0 ~ pat { print repl; done=1; next }
        { print }
        END { if (!done) print repl }
      ' "$file" > "$tmpf" && mv -f "$tmpf" "$file" || { rm -f "$tmpf"; die "failed to update alias in $file"; }
      echo "Updated cc alias in $file"
    else
      printf '\n%s\n' "$line" >> "$file"
      echo "Added '$line' to $file"
    fi
  }
  local rc_files=()
  [ -f "$HOME/.zshrc" ] && rc_files+=("$HOME/.zshrc")
  [ -f "$HOME/.bashrc" ] && rc_files+=("$HOME/.bashrc")
  [ -f "$HOME/.bash_profile" ] && rc_files+=("$HOME/.bash_profile")
  [ -f "$HOME/.profile" ] && rc_files+=("$HOME/.profile")
  if [ ${#rc_files[@]} -eq 0 ]; then
    read -r _rc <<< "$(default_rc)"
    rc_files=("$_rc")
  fi
  local f
  for f in "${rc_files[@]}"; do
    touch "$f"
    set_alias "$f" '^[[:space:]]*alias[[:space:]]+aic=.*$' "alias aic='cc-profile'"
  done
  if [ -f "$HOME/.config/fish/config.fish" ]; then
    touch "$HOME/.config/fish/config.fish"
    set_alias "$HOME/.config/fish/config.fish" '^[[:space:]]*alias[[:space:]]+aic([[:space:]]|$).*$' "alias aic cc-profile"
  fi

  case ":$PATH:" in
    *":$bin_dir:"*)
      found=$(command -v cc-profile || true)
      if [ "$found" != "$dest" ]; then
        echo "Warning: $found comes first on your PATH and will be used instead." >&2
      fi;;
    *)
      case "${SHELL##*/}" in
        zsh|bash) rc=$(default_rc);;
        *) rc="";;
      esac
      echo "$bin_dir is not on your PATH yet."
      if [ -n "$rc" ]; then
        echo "Run this, then open a new terminal:"
        echo "  echo 'export PATH=\"$bin_dir:\$PATH\"' >> $rc"
      else
        echo "Add it in your shell's config, then open a new terminal."
      fi;;
  esac
  command -v claude >/dev/null || echo "Claude Code isn't on your PATH: https://code.claude.com/docs/en/setup"
  echo "Get started: aic add work"
}

main
