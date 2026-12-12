{ defaultHomeManager }:
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib) mkEnableOption mkOption types;
  cfg = config.programs.fhsbox;
in
{
  options.programs.fhsbox = {
    enable = mkEnableOption "FHS application and development sandbox (fhsbox)";

    # ── 實例識別與 CLI 指令命名 ──
    name = mkOption {
      type = types.strMatching "[a-zA-Z0-9_-]+";
      default = "fhsbox";
      example = "dev-fhs";
      description = ''
        沙箱的內部識別名稱，用於 buildFHSEnv 衍生名稱、狀態目錄（.local/state/<name>）、
        鎖檔目錄（.<name>/lock）、備份後綴（.<name>-backup）與預設指令前綴。
      '';
    };

    envMarker = mkOption {
      type = types.strMatching "[A-Z_][A-Z0-9_]*";
      default = "FHSBOX";
      example = "DEV_SANDBOX";
      description = ''
        在沙箱內匯出為 1 的環境變數名稱。
        用於讓啟動器偵測是否已在沙箱內（避免重複套層），以及讓 reset 指令掃描執行中的沙箱程序。
      '';
    };

    commands = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "是否在主機與沙箱安裝互動式 shell、run 與 reset 輔助指令。";
      };

      prefix = mkOption {
        type = types.strMatching "[a-zA-Z0-9_-]+";
        default = cfg.name;
        defaultText = lib.literalExpression "config.programs.fhsbox.name";
        example = "dev";
        description = "CLI 輔助指令的預設前綴（例如設為 \"dev\" 會產生 dev-shell、dev-run、dev-reset）。";
      };

      shell = mkOption {
        type = types.strMatching "[a-zA-Z0-9._-]+";
        default = "${cfg.commands.prefix}-shell";
        defaultText = lib.literalExpression ''"''${config.programs.fhsbox.commands.prefix}-shell"'';
        description = "進入沙箱互動式 shell 的指令名稱。";
      };

      run = mkOption {
        type = types.strMatching "[a-zA-Z0-9._-]+";
        default = "${cfg.commands.prefix}-run";
        defaultText = lib.literalExpression ''"''${config.programs.fhsbox.commands.prefix}-run"'';
        description = "在沙箱內執行任意指令的命令名稱。";
      };

      reset = mkOption {
        type = types.strMatching "[a-zA-Z0-9._-]+";
        default = "${cfg.commands.prefix}-reset";
        defaultText = lib.literalExpression ''"''${config.programs.fhsbox.commands.prefix}-reset"'';
        description = "重置沙箱 HOME 的指令名稱（支援 --undo、--purge、--force）。";
      };
    };

    # ── 儲存位置與路徑 ──
    root = mkOption {
      type = types.strMatching "/.*";
      example = "/persist/sandbox";
      description = ''
        沙箱實體資料的根目錄（必須為絕對路徑，不可使用字面 ~，若要放家目錄底下請寫
        "''${config.home.homeDirectory}/.sandbox"）。底下會自動管理：
          home/       沙箱的 HOME（可隨時用 reset 指令重置）
          home.prev/  上一次重置備份的 HOME（可用 --undo 換回、--purge 刪除）
          keep/       保留區（keep 選項列出的目錄）
          shared/     與主機共用的實體資料夾（host.sharedDirs）
        可放於 $HOME 之外（如 /persist/sandbox）或 $HOME 底下（如 ~/.sandbox）；
        當位於 $HOME 底下且啟用 host.sharedDirs 時，會自動在 bwrap 內掛入 <root>/shared 以維持 symlink 可解析。
      '';
    };

    home = mkOption {
      type = types.str;
      default = config.home.homeDirectory;
      defaultText = lib.literalExpression "config.home.homeDirectory";
      description = "沙箱內 ~ 的掛載路徑（預設與主機家目錄同路徑、不同內容）。";
    };

    keep = mkOption {
      type = types.listOf (types.strMatching "[^/].*");
      default = [ ];
      example = [
        ".config/mozilla"
        ".local/state/bash"
      ];
      description = ''
        重置沙箱 HOME 後仍會保留的目錄清單（相對於 ~，只能是目錄不可為單一檔案）。
        實際存放於 <root>/keep/<路徑>，啟動時 bind mount 回沙箱原位；
        新增項目若原本存在於 <root>/home 內，啟動時會自動搬進保留區。
      '';
    };

    ensureFiles = mkOption {
      type = types.listOf (types.strMatching "[^/].*");
      default = [ ];
      example = [ ".gitconfig" ];
      description = ''
        沙箱 HOME 內必須存在的檔案（相對於 ~），不存在時自動建立空檔，已存在則不動。
        常用於讓工具將可變設定寫入可寫檔案而非嘗試修改 Nix 宣告的唯讀 symlink。
      '';
    };

    symlinks = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        persist = "/persist";
      };
      description = ''
        在沙箱 ~ 底下建立的符號連結（屬性名為相對於 ~ 的路徑，屬性值為目標路徑）。
        透過 bubblewrap 的 --symlink 掛載。
      '';
    };

    # ── FHS 環境與 Shell ──
    packages = mkOption {
      type = types.functionTo (types.listOf types.package);
      default = _: [ ];
      example = lib.literalExpression "p: with p; [ gcc pkg-config ripgrep ]";
      description = ''
        FHS 樹的套件（buildFHSEnv 的 targetPkgs），相當於一般發行版的 /usr（函式庫、編譯工具、CLI）。
        可在多個模組中分別宣告，會自動合併。
      '';
    };

    multiPkgs = mkOption {
      type = types.nullOr (types.functionTo (types.listOf types.package));
      default = null;
      description = "選用的多架構套件（buildFHSEnv 的 multiPkgs，例如 32 位元函式庫）。";
    };

    extraOutputsToInstall = mkOption {
      type = types.listOf types.str;
      default = [ "dev" ];
      description = "額外安裝進 FHS /usr 的套件輸出（預設包含 dev 以提供 /usr/include 標頭檔）。";
    };

    extraBwrapArgs = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "--ro-bind-try"
        "/opt/data"
        "/opt/data"
      ];
      description = "附加到 buildFHSEnv.extraBwrapArgs 尾端的額外 bubblewrap 參數。";
    };

    extraProfile = mkOption {
      type = types.lines;
      default = "";
      description = "附加到 buildFHSEnv.profile 尾端的額外 shell 腳本（每次進入沙箱時執行）。";
    };

    env = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        NIXOS_OZONE_WL = "1";
        EDITOR = "nvim";
      };
      description = "沙箱內的靜態環境變數（值會以純文字跳脫，不會展開 $VAR；需要展開變數請寫在 hm.home.sessionVariables）。";
    };

    path = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "$HOME/.local/bin"
        "$HOME/.cargo/bin"
      ];
      description = "加在沙箱 PATH 最前面的目錄清單（可使用 $HOME）。";
    };

    shell = {
      package = mkOption {
        type = types.package;
        default = pkgs.bashInteractive;
        defaultText = lib.literalExpression "pkgs.bashInteractive";
        description = "沙箱互動式 shell 使用的套件。";
      };

      executable = mkOption {
        type = types.str;
        default = "${cfg.shell.package}/bin/${cfg.shell.package.meta.mainProgram or "bash"}";
        defaultText = lib.literalExpression ''"''${config.programs.fhsbox.shell.package}/bin/''${config.programs.fhsbox.shell.package.meta.mainProgram or "bash"}"'';
        description = "互動式 shell 執行檔的完整路徑。";
      };

      setShellEnv = mkOption {
        type = types.bool;
        default = true;
        description = "是否在沙箱內將 SHELL 環境變數設為 shell.executable（避免內建終端機開成主機的 shell）。";
      };

      bashrc = mkOption {
        type = types.lines;
        default = "";
        example = ''
          eval "$(mise activate bash)"
          alias ll='ls -la'
        '';
        description = ''
          由 Nix 管理的沙箱 shell 設定，唯讀掛載於 ~/.host/<name>.bashrc；
          重置沙箱 HOME 也不會消失。搭配 shell.injectBashrc 會自動從沙箱 ~/.bashrc 載入。
        '';
      };

      injectBashrc = mkOption {
        type = types.bool;
        default = true;
        description = "當 shell.bashrc 非空時，啟動沙箱前自動確保沙箱 ~/.bashrc 會載入 ~/.host/<name>.bashrc。";
      };
    };

    # ── 內部 Home Manager ──
    hm = mkOption {
      type = types.deferredModule;
      default = { };
      example = lib.literalExpression ''
        {
          programs.firefox.enable = true;
          programs.git = {
            enable = true;
            settings.user.name = "Alice";
          };
          fhsbox.ensureFiles = [ ".gitconfig" ];
        }
      '';
      description = ''
        沙箱內部的獨立 Home Manager 設定（家目錄指向沙箱內的 ~）。
        可使用標準 programs.* 與 home.packages，並可使用 fhsbox.exclude、fhsbox.ensureFiles
        以及唯讀的 config.fhsbox.keep（供 assertions 檢查）。
        不執行主機端 activation 腳本，改由進入沙箱時自動同步設定檔 symlink。
      '';
    };

    hmConfig = mkOption {
      type = types.raw;
      readOnly = true;
      description = "內部 Home Manager（programs.fhsbox.hm）評估後的 config 結果（唯讀）。";
    };

    homeManager = {
      flake = mkOption {
        type = types.raw;
        default = defaultHomeManager;
        defaultText = lib.literalExpression "<fhsbox flake input home-manager>";
        description = "用於評估內部 Home Manager 的 home-manager flake（需提供 lib.homeManagerConfiguration）。";
      };

      pkgs = mkOption {
        type = types.pkgs;
        default = pkgs;
        defaultText = lib.literalExpression "pkgs";
        description = "傳給內部 homeManagerConfiguration 的 pkgs 實例。";
      };

      extraSpecialArgs = mkOption {
        type = types.attrsOf types.anything;
        default = { };
        example = lib.literalExpression "{ inherit inputs pkgs-unstable username; }";
        description = "傳遞給內部 Home Manager 模組的 extraSpecialArgs。";
      };

      stateVersion = mkOption {
        type = types.str;
        default = config.home.stateVersion;
        defaultText = lib.literalExpression "config.home.stateVersion";
        description = "內部 Home Manager 的 home.stateVersion。";
      };

      silentDefaults = mkOption {
        type = types.bool;
        default = true;
        description = "是否為內部 Home Manager 套用沙箱友善的預設值（關閉 manpages、news、xdg.mime、programs.man，皆以 mkDefault 設定可覆蓋）。";
      };
    };

    # ── 主機暴露設定 ──
    exclude = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "git" ];
      description = ''
        不要從 hm.home.packages 暴露到主機（不產生主機啟動器與 .desktop）的程式名稱，
        比對套件的 meta.mainProgram 或 pname。被排除的套件仍可在沙箱內使用。
      '';
    };

    launchers = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "是否為主機產生沙箱程式的輕量啟動器指令。";
      };
    };

    desktop = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "是否匯出改寫 Exec= 後的 .desktop 檔與圖示到主機與沙箱 profile。";
      };
    };

    # ── 主機邊界 ──
    host = {
      readOnly = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = ''
          從主機家目錄唯讀掛進沙箱的路徑（相對於 ~，主機不存在時略過）。
          注意：請勿加入 .nix-profile，沙箱內該路徑會由沙箱自己的 profile 取代。
        '';
      };

      shared = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "從主機家目錄可寫掛進沙箱的路徑（相對於 ~，主機不存在時略過）。";
      };

      sharedDirs = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "Downloads" ];
        description = ''
          必須與主機共用的資料夾（相對於 ~，可寫）。
          實體存放於 <root>/shared/<名稱>，主機與沙箱家目錄皆建立 symlink 指向該位置，
          reset 不會影響其中檔案。
        '';
      };

      layered = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          ".ssh/config" = "Include @host@";
        };
        description = ''
          兩層設定檔：主機版本唯讀掛載於 ~/.host/<路徑>，沙箱內的 ~/<路徑> 為可寫一般檔案，
          在不存在或為空時寫入指定內容（@host@ 會替換為主機版本掛載路徑）。
        '';
      };

      inheritLook = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "是否從主機的 home.packages 挑選字型、主題、圖示與 GTK 輸入法模組放入沙箱的 ~/.nix-profile。";
        };

        pathsToLink = mkOption {
          type = types.listOf types.str;
          default = [
            "/share/fonts"
            "/share/themes"
            "/share/icons"
            "/lib/X11/fonts"
            "/etc/gtk-2.0"
            "/etc/gtk-3.0"
          ];
          description = "從主機 home.packages 抽取進沙箱 profile 的子路徑清單。";
        };
      };
    };

    # ── 可選整合功能 ──
    integrations = {
      xdgOpenPortal = {
        enable = mkEnableOption "xdg-open wrapper forwarding non-file URIs to org.freedesktop.portal.OpenURI";
      };

      podman = {
        enable = mkEnableOption "podman --remote wrapper and DOCKER_HOST forwarding inside the sandbox";

        dockerAlias = mkOption {
          type = types.bool;
          default = true;
          description = "同時提供指向 podman --remote 的 docker 包裝指令。";
        };

        socketPath = mkOption {
          type = types.str;
          default = "\${XDG_RUNTIME_DIR}/podman/podman.sock";
          description = "用來組合 DOCKER_HOST=unix://<socketPath> 的 socket 路徑（支援 sessionVariables 展開）。";
        };
      };

      sshAgent = {
        enable = mkEnableOption "automatic SSH_AUTH_SOCK fallback probing in sandbox session variables";

        sockets = mkOption {
          type = types.listOf types.str;
          default = [
            "ssh-agent"
            "keyring/ssh"
            "gcr/ssh"
          ];
          description = "當 SSH_AUTH_SOCK 未設定時，依序在 $XDG_RUNTIME_DIR 下探測的 socket 相對路徑。";
        };
      };
    };

    # ── 可選常用預設（Presets）──
    presets = {
      desktopHost = {
        enable = mkEnableOption "standard desktop host readOnly look paths and shared XDG user directories";
      };

      sshConfig = {
        enable = mkEnableOption "layered .ssh/config and shared .ssh/known_hosts";
      };

      desktopLibs = {
        enable = mkEnableOption "common FHS runtime libraries for Wayland/X11/GL/Vulkan/Electron/LSP binaries";
      };

      userPaths = {
        enable = mkEnableOption "standard user-local bin directories in PATH and npm_config_prefix";
      };

      bashHistory = {
        enable = mkEnableOption "persistent bash history in keep (.local/state/bash) and sandbox prompt";
      };
    };
  };
}
