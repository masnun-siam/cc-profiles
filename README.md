<div align="center">

# cc-profiles

### 🔀 Two accounts. One terminal each. Zero logging out.

Run multiple Claude Code accounts **at the same time** — each with its own login,
history and usage limits — while sharing every skill, agent, command, plugin and
setting.

> **The problem:** Claude Code has one login per machine. Two accounts means
> logging out, logging in, and losing your place.
>
> **The fix:** one command per account. `cc-profile work` in one terminal,
> `claude` in the other — both live, both fully configured.

[![Install](https://img.shields.io/badge/install-one%20command-black?style=for-the-badge)](#install)
[![Platform](https://img.shields.io/badge/macOS%20%2B%20Linux-no%20sudo-blue?style=for-the-badge)](#install)
[![Deps](https://img.shields.io/badge/deps-bash%20%2B%20python3-green?style=for-the-badge)](#how-it-works)
[![License](https://img.shields.io/badge/license-MIT-lightgrey?style=for-the-badge)](#license)

```bash
curl -fsSL https://raw.githubusercontent.com/masnun-siam/cc-profiles/main/install.sh | bash
```

</div>

<p align="center">
  <img src="assets/demo.gif" alt="Two Claude Code accounts running at the same time" width="960">
</p>

## ✨ Why cc-profiles

- ⚡ **Parallel accounts** — each profile has its own login, history and usage limits.
- 🧩 **Shared setup** — add a skill, agent or plugin once and every profile has it.
- 🔌 **Custom endpoints** — point a profile at any base URL with its own key and models.
- 🎯 **One command per profile** — `cc-profile add work` gives you `cc_work`.
- 🧹 **Clean delete** — `cc-profile delete work` removes the profile and its command.

## 🚀 Quick start

```bash
# 1. Install
curl -fsSL https://raw.githubusercontent.com/masnun-siam/cc-profiles/main/install.sh | bash

# 2. Open your second account (log in with /login on first run)
cc-profile work

# 3. Keep your first account running, right alongside it
claude
```

## How it works

Claude Code keeps all of its state in one directory, overridable with the
`CLAUDE_CONFIG_DIR` environment variable. Two directories means two independent
logins. That is the entire trick — this script just creates the second directory and
symlinks the shared parts back to your main `~/.claude`, so you configure things once.

One bash script. No dependencies beyond `bash` and `python3` (used to copy your MCP
server list into a new profile, and to save custom endpoints).

## Install

> macOS and Linux · no sudo · bash 3.2+ (stock macOS works)

**1 — Install**

```bash
curl -fsSL https://raw.githubusercontent.com/masnun-siam/cc-profiles/main/install.sh | bash
```

Puts `cc-profile` in `~/.local/bin` (prints the `PATH` line if needed). Re-run to update.

**2 — Open your second account**

```bash
cc-profile work   # first run: /login inside it
```

**3 — Keep both running**

```bash
claude            # your original account, in another terminal
```

<details>
<summary>Other install options</summary>

**Homebrew**

```bash
brew install masnun-siam/tap/cc-profiles
```

**From a clone**

```bash
git clone https://github.com/masnun-siam/cc-profiles.git
sudo ln -s "$PWD/cc-profiles/bin/cc-profile" /usr/local/bin/cc-profile
```

**Custom location / pinned tag** — set vars on the `bash` side of the pipe:

```bash
curl ... | CC_PROFILE_BIN_DIR=~/bin bash
curl ... | CC_PROFILES_REF=v1.0.0 bash
```

**Short alias** (do *not* name it `cc` — that's the C compiler):

```bash
echo "alias aic='cc-profile'" >> ~/.zshrc   # or ~/.bashrc
```

</details>

## Use

Profiles are created on demand — a third account is just `cc-profile client-x`.
No profile in mind? Run bare `cc-profile` in a terminal and pick from a menu.

| 🎯 | Command | What it does |
|---|---|---|
| ▶️ | `cc-profile <name> [claude args]` | Open a profile, creating it if needed |
| ⚡ | `cc_<name> [claude args]` | Same, as its own command |
| ➕ | `cc-profile add <name>` | Create it first — subscription or custom endpoint |
| ✏️ | `cc-profile edit <name>` | Endpoint, rename, or shared/private toggles |
| 🗑️ | `cc-profile delete <name>` | Remove profile + its command (`-y` to skip confirm) |

Profiles live in `~/.claude-profiles/<name>/`. Names can use letters, digits, `.`, `_`
and `-`; `add` and `delete` are reserved.

### One command per profile

Every profile also gets its own executable, `~/.local/bin/cc_<name>`, created by `add`
or on first run:

```bash
cc_work                    # same as: cc-profile work
cc_work -p "hi"
```

An existing file with that name that isn't the profile's own launcher is left alone.

### Custom base URL and key

```bash
cc-profile add gateway     # first asks: subscription or custom endpoint?
```

Choose **Subscription** for a normal profile that uses `/login`, or **Custom endpoint**
to enter a base URL, API key, and optional models. Every profile has its own
`endpoint.json`, so you can add as many custom profiles as you like — each with its own
URL and key. For scripts, pass flags and send the key on stdin, which keeps it out of
`ps` and your shell history:

```bash
printf '%s' "$MY_KEY" | cc-profile add gateway \
  --base-url https://gateway.example.com --key-stdin \
  --model my-model --small-model my-small-model
```

The key is stored as `ANTHROPIC_API_KEY`. `--model` also covers the `opus` and `sonnet`
aliases; `--small-model` covers `haiku`. Run `add` again to replace the endpoint or
rotate the key.

With an API key, Claude Code asks on first launch whether to use it. Choose **Yes**; the
default is No, which sends you to the login screen.

### Edit a profile

`edit` changes an existing profile in place — login and session state are kept.
Omitted fields keep their current values:

```bash
printf '%s' "$NEW_KEY" | cc-profile edit gateway --key-stdin   # rotate the key
cc-profile edit gateway --model my-model --small-model my-small   # change models
cc-profile edit gateway --rename gw                               # rename + launcher
cc-profile edit work --private settings.json                      # give this profile its own copy
cc-profile edit work --shared settings.json                       # share it again
```

`--private` replaces the symlink with a real copy of the shared item, recorded
in `.cc-profile.json`; `--shared` re-links it. Any of the three kinds of edit
can be combined in one call.

The key is stored **in plain text** in `~/.claude-profiles/<name>/endpoint.json`,
readable only by you (mode 600). These profiles don't accept `--settings`, because it
would override that file.

### Delete a profile

```bash
cc-profile delete work     # asks first; -y skips the question
```

Removes the profile folder (login or key, session history) and its `cc_work` executable.
Your shared `~/.claude` is untouched. On macOS, run `/logout` in the profile first: its
Keychain entry lives outside the folder.

## What's shared, what isn't

**Shared** — symlinked to `~/.claude`, so it stays live: add a skill once and every
profile sees it immediately.

```
skills  agents  commands  hooks  plugins  CLAUDE.md
settings.json  output-styles  statusline-command.sh
```

Requires bash (3.2 is fine, so stock macOS works) and, optionally, `python3` to copy
your MCP server list into a new profile — without it the profile starts with none.

`plugins/` is shared whole — the marketplace registry, the installed plugin code in
`plugins/cache/`, and each plugin's own state in `plugins/data/`. Install a plugin once
and every profile has it, at the same version, with the same data.

**Separate** — each profile gets its own:

```
credentials  endpoint.json  .claude.json  .cc-profile.json  projects  sessions
history.jsonl  todos  shell-snapshots
```

Those are written while Claude is running, so sharing them between two live processes
would race. Anything not named in either list is simply left out and recreated by
Claude on first launch.

MCP servers are copied from `~/.claude.json` once, at profile creation, then diverge.
Add later servers with `claude mcp add` inside the profile. The `oauthAccount` key is
deliberately never copied — that's the identity being split.

## Things to know

- `settings.json` is a symlink, so `/config` in **either** profile edits both. If you
  want them to differ, replace the symlink with a copy:
  `cp ~/.claude/settings.json ~/.claude-profiles/work/settings.json`.
- Plugin state in `plugins/data/` is shared too, so a plugin that keeps a database
  (memory plugins, workflow trackers) sees both accounts' activity as one stream. That
  is usually what you want from one person with two accounts, but it does mean two
  running profiles write to the same files.
- Usage limits are per-account. That's the point.
- Credentials really are per-profile. Claude Code stores `.credentials.json` under
  `CLAUDE_CONFIG_DIR`, and on macOS
  [keys the Keychain entry to that directory too](https://code.claude.com/docs/en/authentication#credential-management),
  so a session with a different config dir reads a different entry. Two logins coexist.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `CC_PROFILE_ROOT` | `~/.claude-profiles` | where profiles live |
| `CC_PROFILE_SRC` | `~/.claude` | config directory to share from |
| `CC_PROFILE_BIN_DIR` | `~/.local/bin` | where `cc_<name>` executables go, and where `install.sh` installs |
| `CC_CLAUDE_BIN` | `claude` | binary to exec |
| `CC_CLAUDE_ARGS` | *(empty)* | args prepended to every run |

If your normal `claude` invocation carries flags, put them in `CC_CLAUDE_ARGS` so
profiles behave identically:

```bash
export CC_CLAUDE_ARGS="--allow-dangerously-skip-permissions"
```

## Verify

```bash
bash test.sh
```

Builds a throwaway profile in a temp directory against a stub `claude`, then asserts
the shared symlinks resolve, the private state is absent, the seeded config has
`mcpServers` and no `oauthAccount`, re-running is idempotent, and bad usage exits
non-zero. It also covers launchers, custom endpoints, delete and `install.sh`. Touches nothing real.

Then the live check:

1. Terminal A: `cc-profile work`, `/login` with the second account.
2. Terminal B, at the same time: `claude`, then `/status`. It shows your original
   account, and A stays logged in.
3. In A: `/skills`, `/agents` and `/plugin` list the same entries as B; `/mcp` shows
   your servers.

## Uninstall

Run `cc-profile delete <name>` for each profile, then remove the script and any alias:

```bash
rm ~/.local/bin/cc-profile              # installed with curl
brew uninstall cc-profiles              # installed with Homebrew
```

Nothing under `~/.claude` is ever modified — the script only reads from it and creates
symlinks pointing at it.

## Star history

[![Star History Chart](https://api.star-history.com/svg?repos=masnun-siam/cc-profiles&type=Date)](https://star-history.com/#masnun-siam/cc-profiles&Date)

## License

MIT

---

If cc-profiles saves you from logging out and back in, [give it a star](https://github.com/masnun-siam/cc-profiles) ⭐
