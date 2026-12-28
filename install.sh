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

  case ":$PATH:" in
    *":$bin_dir:"*)
      found=$(command -v cc-profile || true)
      if [ "$found" != "$dest" ]; then
        echo "Warning: $found comes first on your PATH and will be used instead." >&2
      fi;;
    *)
      case "${SHELL##*/}" in
        zsh) rc="$HOME/.zshrc";;
        bash) if [ "$(uname -s)" = Darwin ]; then rc="$HOME/.bash_profile"; else rc="$HOME/.bashrc"; fi;;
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
  echo "Get started: cc-profile add work"
}

main
