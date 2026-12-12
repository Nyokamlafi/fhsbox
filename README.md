# fhsbox

**English** | [繁體中文](./README.zh-TW.md)

A reusable Home Manager Nix Flake (`programs.fhsbox.*`) that builds a shared FHS application and development sandbox powered by `buildFHSEnv` (`bubblewrap`) and an isolated inner Home Manager configuration.

`fhsbox` keeps your host `$HOME` clean from stray dotfiles and solves dynamic-linking compatibility issues on NixOS (such as prebuilt LSPs, toolchains, and proprietary binaries), while still letting sandboxed apps launch seamlessly from your host terminal, application menu, and desktop handlers.

> **Scope note**: `fhsbox` is designed for **cleanliness, FHS compatibility, and resettable state**, not as a security boundary (`/persist`, `/run`, and `/nix` remain shared with the host).

---

## Installation

Add `fhsbox` to your NixOS / Home Manager `flake.nix` inputs:

### GitHub / HTTPS (Public Repo)

```nix
inputs = {
  fhsbox = {
    url = "github:<user>/fhsbox";
    # Or using an explicit Git HTTPS URL (works with GitHub, GitLab, Codeberg, Forgejo, etc.):
    # url = "git+https://github.com/<user>/fhsbox.git";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.home-manager.follows = "home-manager";
  };
};
```

<details>
<summary>Alternative sources (Private repo or local path)</summary>

- **Private repo via HTTPS + Access Token**: Use `github:<user>/fhsbox` and inject an access token via `sops-nix` / `agenix` (avoiding plaintext tokens in `/nix/store`):
  ```nix
  nix.extraOptions = "!include /run/secrets/nix-access-tokens";
  # File contents: access-tokens = github.com=ghp_...
  ```
- **Private repo via SSH**:
  ```nix
  fhsbox.url = "git+ssh://git@github.com/<user>/fhsbox.git";
  ```
- **Local path (development / single-machine)**:
  ```nix
  fhsbox.url = "git+file:///persist/fhsbox"; # or "path:/persist/fhsbox"
  ```

</details>

---

## Quick Start

Import `inputs.fhsbox.homeManagerModules.default` in your Home Manager configuration:

```nix
{ config, inputs, ... }:
{
  imports = [ inputs.fhsbox.homeManagerModules.default ];

  programs.fhsbox = {
    enable = true;
    root = "${config.home.homeDirectory}/.sandbox"; # or "/persist/sandbox"

    integrations = {
      xdgOpenPortal.enable = true;
      podman.enable = true;
      sshAgent.enable = true;
    };

    presets = {
      desktopHost.enable = true;
      sshConfig.enable = true;
      desktopLibs.enable = true;
      userPaths.enable = true;
      bashHistory.enable = true;
    };

    host.sharedDirs = [ "Downloads" ];
    keep = [ ".config/mozilla" ];

    hm = {
      programs.firefox.enable = true;
      programs.git = {
        enable = true;
        settings.user.name = "Your Name";
      };
      fhsbox.ensureFiles = [ ".gitconfig" ];
    };
  };
}
```

See [examples/home-config.nix](./examples/home-config.nix) for a full real-world configuration example.

---

## Storage Layout

```text
<root>/
├── home/        # Sandbox ~ (bind-mounted to programs.fhsbox.home; resettable anytime)
├── home.prev/   # Previous HOME backed up on reset (restorable via --undo, removable via --purge)
├── keep/        # Persistent directories (programs.fhsbox.keep, bind-mounted back into ~)
└── shared/      # Directories shared with the host (host.sharedDirs, symlinked on both sides)
```

---

## Options Reference (`programs.fhsbox.*`)

### Core & Naming
- `enable`: Enable the sandbox module (default: `false`).
- `name`: Internal instance identifier (default: `"fhsbox"`), used for `buildFHSEnv`, state/lock directories, and the default command prefix.
- `envMarker`: Environment variable exported as `=1` inside the sandbox (default: `"FHSBOX"`).
- `commands.{enable, prefix, shell, run, reset}`: Customize CLI helper command names (e.g., setting `commands.prefix = "dev"` creates `dev-shell`, `dev-run`, `dev-reset`).

### Storage & Persistence
- `root`: **Required** absolute path for physical sandbox storage (e.g. `"/persist/sandbox"` or `"${config.home.homeDirectory}/.sandbox"`). When placed inside `$HOME` with `host.sharedDirs` enabled, `<root>/shared` is automatically bind-mounted inside `bwrap` so symlinks resolve cleanly.
- `home`: Path of `~` inside the sandbox (default: `config.home.homeDirectory`).
- `keep`: Directories relative to `~` persisted across resets (directories only, not single files).
- `ensureFiles`: Files relative to `~` ensured to exist on launch (created empty if absent).
- `symlinks`: Extra `--symlink` entries created under sandbox `~` (e.g. `{ persist = "/persist"; }`).

### FHS Environment & Shell
- `packages`: `p: [ ... ]` installed into FHS `/usr` (`buildFHSEnv.targetPkgs`; merges across modules).
- `multiPkgs`: Optional multi-arch `buildFHSEnv.multiPkgs` (e.g. 32-bit libraries).
- `extraOutputsToInstall`: Extra package outputs installed into `/usr` (default: `[ "dev" ]`).
- `extraBwrapArgs`: Extra raw arguments appended to `buildFHSEnv.extraBwrapArgs`.
- `extraProfile`: Extra shell lines appended to `buildFHSEnv.profile`.
- `env`: Static literal environment variables exported inside the sandbox.
- `path`: Directories prepended to sandbox `PATH` (supports `$HOME`).
- `shell.{package, executable, setShellEnv, bashrc, injectBashrc}`: Interactive shell and managed `bashrc` settings.

### Inner Home Manager (`hm` & `homeManager.*`)
- `hm`: Deferred Home Manager module evaluated for the sandbox `~`. Inside `hm`, you can use:
  - `fhsbox.exclude`: Program names (`meta.mainProgram` or `pname`) not exposed to the host.
  - `fhsbox.ensureFiles`: Merged into outer `programs.fhsbox.ensureFiles`.
  - `config.fhsbox.keep`: Read-only mirror of outer `keep` for writing assertions.
- `hmConfig`: Read-only evaluated inner Home Manager `config`.
- `homeManager.{flake, pkgs, extraSpecialArgs, stateVersion, silentDefaults}`: Controls inner `homeManagerConfiguration` evaluation.

### Host Exposure & Boundary
- `exclude`, `launchers.enable`, `desktop.enable`: Control host wrapper launchers and rewritten `.desktop`/icon exports.
- `host.{readOnly, shared, sharedDirs, layered}`: Fine-grained boundary between host `~` and sandbox `~`.
- `host.inheritLook.{enable, pathsToLink}`: Extracts host fonts, themes, icons, and GTK input method modules from host `home.packages` into the sandbox's `~/.nix-profile`.

### Opt-in Integrations (`integrations.*`)
- `integrations.xdgOpenPortal.enable`: Prepends an `xdg-open` wrapper forwarding non-`file:` URIs to `org.freedesktop.portal.OpenURI`.
- `integrations.podman.{enable, dockerAlias, socketPath}`: Adds `podman --remote` (and optional `docker`) wrappers plus `DOCKER_HOST`.
- `integrations.sshAgent.{enable, sockets}`: Automatically probes `$XDG_RUNTIME_DIR` for an active SSH agent socket when `SSH_AUTH_SOCK` is unset.

### Opt-in Presets (`presets.*`)
- `presets.desktopHost.enable`: Standard desktop read-only look paths (GTK, fontconfig, icons, dconf, `mimeapps.list`) and shared XDG user directories.
- `presets.sshConfig.enable`: Layered `.ssh/config` (`Include @host@`) and shared `.ssh/known_hosts`.
- `presets.desktopLibs.enable`: Common FHS shared libraries for Wayland, X11, OpenGL, Vulkan, Electron, audio, keyring, and prebuilt LSPs.
- `presets.userPaths.enable`: Standard user-local bin paths (`~/.local/bin`, `~/.cargo/bin`, `~/go/bin`, `~/.bun/bin`, `~/.deno/bin`, mise shims) and `npm_config_prefix`.
- `presets.bashHistory.enable`: Adds `.local/state/bash` to `keep` and configures persistent bash history and a `[<name>]` prompt.

---

## Daily CLI Commands (default prefix `fhsbox`)

| Command | Description |
| --- | --- |
| `fhsbox-shell` | Open an interactive shell inside the sandbox |
| `fhsbox-run <cmd> [args...]` | Run any command inside the sandbox |
| `fhsbox-reset` | Reset sandbox `HOME` (moves current to `home.prev`; `keep` and `sharedDirs` are untouched) |
| `fhsbox-reset --undo` | Swap `home.prev` back with the current `HOME` |
| `fhsbox-reset --purge` | Permanently delete `home.prev` |
| `fhsbox-reset --force` | Force reset/undo even if sandbox processes are running |
