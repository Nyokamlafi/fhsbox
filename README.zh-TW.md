# fhsbox

[English](./README.md) | **繁體中文**

可重用的 Home Manager FHS 應用程式與開發環境沙箱 Flake（`programs.fhsbox.*`）。

以 Nix `buildFHSEnv`（底層 `bubblewrap`）搭配獨立的內部 Home Manager 建立共用 FHS `/usr` 與隔離的 `$HOME`，解決 NixOS 上動態連結與預編譯二進位檔相容性問題，並避免應用程式在主機家目錄產生雜檔，同時仍可從主機選單、終端機與預設程式無縫啟動。

> **定位說明**：此沙箱旨在提供**整潔、FHS 相容性與可重置性**，並非安全隔離邊界（`/persist`、`/run`、`/nix` 等路徑在沙箱內外一致）。

---

## 引入方式

在你的 NixOS / Home Manager `flake.nix` 的 `inputs` 中加入 `fhsbox`：

### GitHub / HTTPS（公開 Repo）

```nix
inputs = {
  fhsbox = {
    url = "github:<user>/fhsbox";
    # 或使用完整 Git HTTPS URL（適用於 GitHub、GitLab、Codeberg、Forgejo 等任意 Git 託管）：
    # url = "git+https://github.com/<user>/fhsbox.git";
    inputs.nixpkgs.follows = "nixpkgs";
    inputs.home-manager.follows = "home-manager";
  };
};
```

<details>
<summary>其他引入方式（私有 Repo 或本地路徑）</summary>

- **私有 Repo（HTTPS + Access Token）**：維持 `github:<user>/fhsbox`，並透過 `sops-nix` / `agenix` 注入 token（避免明文進入 `/nix/store`）：
  ```nix
  nix.extraOptions = "!include /run/secrets/nix-access-tokens";
  # 檔案內容：access-tokens = github.com=ghp_...
  ```
- **私有 Repo（SSH）**：
  ```nix
  fhsbox.url = "git+ssh://git@github.com/<user>/fhsbox.git";
  ```
- **本地路徑（開發或單機使用）**：
  ```nix
  fhsbox.url = "git+file:///persist/fhsbox"; # 或 "path:/persist/fhsbox"
  ```

</details>

---

## 快速開始

在你的 Home Manager 配置中匯入 `inputs.fhsbox.homeManagerModules.default`：

```nix
{ config, inputs, ... }:
{
  imports = [ inputs.fhsbox.homeManagerModules.default ];

  programs.fhsbox = {
    enable = true;
    root = "${config.home.homeDirectory}/.sandbox"; # 或 "/persist/sandbox"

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

完整設定與遷移範例請見 [examples/home-config.nix](./examples/home-config.nix)。

---

## 目錄與資料結構

```text
<root>/
├── home/        # 沙箱的 ~（掛載至 programs.fhsbox.home，可隨時 reset）
├── home.prev/   # 上一次 reset 備份的 HOME（可用 --undo 換回、--purge 刪除）
├── keep/        # 保留區（programs.fhsbox.keep 列出的目錄，啟動時 bind mount 回原位）
└── shared/      # 與主機共用的實體資料夾（host.sharedDirs，兩端以 symlink 指向）
```

---

## 選項總覽（`programs.fhsbox.*`）

### 核心與命名
- `enable`：啟用模組（預設 `false`）。
- `name`：實例名稱（預設 `"fhsbox"`），用於 `buildFHSEnv`、狀態/鎖檔目錄與預設指令前綴。
- `envMarker`：沙箱內匯出為 `1` 的環境變數（預設 `"FHSBOX"`）。
- `commands.{enable, prefix, shell, run, reset}`：自訂 CLI 輔助指令名稱（例如設 `commands.prefix = "dev"` 會產生 `dev-shell`、`dev-run`、`dev-reset`）。

### 路徑與持久化
- `root`：**必填**，實體資料根目錄（必須為絕對路徑，例如 `"/persist/sandbox"` 或 `"${config.home.homeDirectory}/.sandbox"`；放 `$HOME` 底下並啟用 `host.sharedDirs` 時，會自動掛入 `<root>/shared` 以確保 symlink 可解析）。
- `home`：沙箱內 `~` 的路徑（預設 `config.home.homeDirectory`）。
- `keep`：重置後保留的目錄清單（相對於 `~`，僅支援目錄）。
- `ensureFiles`：啟動時確保存在的檔案清單（相對於 `~`）。
- `symlinks`：於沙箱 `~` 底下建立的額外 `--symlink`（例如 `{ persist = "/persist"; }`）。

### FHS 環境與 Shell
- `packages`：`p: [ ... ]`，安裝到 FHS `/usr` 的套件（支援多模組自動合併）。
- `multiPkgs`：選用多架構套件（例如 32 位元函式庫）。
- `extraOutputsToInstall`：預設 `[ "dev" ]`。
- `extraBwrapArgs`：附加到 `buildFHSEnv.extraBwrapArgs` 的額外參數。
- `extraProfile`：附加到 `buildFHSEnv.profile` 的額外 shell 腳本。
- `env`：沙箱內靜態環境變數（字面值）。
- `path`：加在沙箱 `PATH` 最前面的目錄。
- `shell.{package, executable, setShellEnv, bashrc, injectBashrc}`：互動式 shell 與 managed bashrc 設定。

### 內部 Home Manager（`hm` 與 `homeManager.*`）
- `hm`：內部 Home Manager 模組（`deferredModule`），內部可使用：
  - `fhsbox.exclude`：不暴露到主機的程式名稱（比對 `meta.mainProgram` 或 `pname`）。
  - `fhsbox.ensureFiles`：合併回外層 `ensureFiles`。
  - `config.fhsbox.keep`：唯讀，讀取外層 `keep` 供 `assertions` 檢查。
- `hmConfig`：唯讀，內部 HM 評估結果。
- `homeManager.{flake, pkgs, extraSpecialArgs, stateVersion, silentDefaults}`：控制內部 `homeManagerConfiguration` 的評估參數。

### 主機暴露與邊界
- `exclude`、`launchers.enable`、`desktop.enable`：控制主機啟動器與 `.desktop` 匯出。
- `host.{readOnly, shared, sharedDirs, layered}`：主機家目錄的共享邊界。
- `host.inheritLook.{enable, pathsToLink}`：從主機 `home.packages` 抽取字型、主題、圖示與 GTK 輸入法模組至沙箱 `~/.nix-profile`。

### 可選整合功能（`integrations.*`）
- `integrations.xdgOpenPortal.enable`：將非 `file:` URI 轉發至主機 `org.freedesktop.portal.OpenURI`。
- `integrations.podman.{enable, dockerAlias, socketPath}`：提供 `podman --remote`（及選用 `docker`）包裝與 `DOCKER_HOST`。
- `integrations.sshAgent.{enable, sockets}`：在 `SSH_AUTH_SOCK` 未設定時自動探測 `$XDG_RUNTIME_DIR` 下的 agent socket。

### 可選預設（`presets.*`）
- `presets.desktopHost.enable`：常見桌面外觀唯讀掛載（GTK、fontconfig、icons、dconf、mimeapps）與 XDG 使用者資料夾共享。
- `presets.sshConfig.enable`：兩層 `.ssh/config`（`Include @host@`）與共享 `.ssh/known_hosts`。
- `presets.desktopLibs.enable`：常見 Wayland/X11/OpenGL/Vulkan/Electron/LSP 動態連結函式庫。
- `presets.userPaths.enable`：`~/.local/bin`、`~/.cargo/bin`、`~/go/bin`、`~/.bun/bin`、`~/.deno/bin`、mise shims 與 `npm_config_prefix`。
- `presets.bashHistory.enable`：將 `.local/state/bash` 加入 `keep` 並設定沙箱提示字元與持久化 bash 歷史。

---

## 日常指令（以預設前綴 `fhsbox` 為例）

| 指令 | 說明 |
| --- | --- |
| `fhsbox-shell` | 進入沙箱互動式 shell |
| `fhsbox-run <指令> [參數…]` | 在沙箱內執行任意指令 |
| `fhsbox-reset` | 重置沙箱 HOME（原目錄改名為 `home.prev`，保留區與 `sharedDirs` 不受影響） |
| `fhsbox-reset --undo` | 將 `home.prev` 與目前 `home` 互換還原 |
| `fhsbox-reset --purge` | 刪除 `home.prev` 釋放空間 |
| `fhsbox-reset --force` | 忽略執行中的沙箱程序強制執行重置／還原 |
