# 遷移範例：在你的 nixos-config（Home Manager）中引入 fhsbox
#
# 1. 在 nixos-config/flake.nix 的 inputs 加入 fhsbox：
#
#    fhsbox = {
#      url = "github:<user>/fhsbox";
#      # 或完整 HTTPS：url = "git+https://github.com/<user>/fhsbox.git";
#      # 或本地開發時：url = "git+file:///persist/fhsbox";
#      inputs.nixpkgs.follows = "nixpkgs";
#      inputs.home-manager.follows = "home-manager";
#    };
#
# 2. 在 homeConfigurations.${username}.modules 加入：
#
#    inputs.fhsbox.homeManagerModules.default
#
# 3. 在 home/sandbox.nix（或 home/default.nix）套用下方設定，原本的 app/ 與 stylix.nix
#    只需將裡面的 sandbox.exclude / sandbox.ensureFiles / config.sandbox.keep
#    改名為 fhsbox.exclude / fhsbox.ensureFiles / config.fhsbox.keep 即可。
{
  inputs,
  pkgs,
  pkgs-unstable,
  username,
  ...
}:

{
  programs.fhsbox = {
    enable = true;

    # 沿用原本 dev-shell / dev-run / dev-reset 與 DEV_SANDBOX 的命名習慣（若不設則預設為 fhsbox-* 與 FHSBOX）
    name = "dev-fhs";
    envMarker = "DEV_SANDBOX";
    commands.prefix = "dev";

    # 沙箱實體資料位置（絕對路徑；可放在 /persist/sandbox 或 "${config.home.homeDirectory}/.sandbox"）
    root = "/persist/sandbox";

    # 在沙箱內建立 ~/persist -> /persist
    symlinks.persist = "/persist";

    # 開啟通用整合功能
    integrations = {
      xdgOpenPortal.enable = true;
      podman.enable = true;
      sshAgent.enable = true;
    };

    # 開啟通用預設（桌面主機邊界、兩層 SSH config、常見 FHS 函式庫、使用者 PATH、持久化 bash 歷史）
    presets = {
      desktopHost.enable = true;
      sshConfig.enable = true;
      desktopLibs.enable = true;
      userPaths.enable = true;
      bashHistory.enable = true;
    };

    # 必須與主機共用的實體資料夾（實體存於 <root>/shared/<名稱>）
    host.sharedDirs = [ "Downloads" ];

    # 重置 HOME 也不會清除的保留目錄（.local/state/bash 已由 bashHistory preset 自動加入）
    keep = [
      ".emacs.d"
      ".config/mozilla"
      ".config/google-chrome"
      ".config/discord"
      ".config/spotify"
      ".config/onlyoffice"
      ".config/nvim"
      ".config/lite-xl"
    ];

    # 個人專屬的 FHS /usr 工具鏈與額外函式庫（會與 desktopLibs preset 自動合併）
    packages =
      p: with p; [
        rustup
        nixd
        nixfmt
        ruff
        biome
        stylua
        lua-language-server
        clang-tools
        gopls
        dotnet-sdk
        nodejs
        typescript
        pyrefly
        go
        gcc
        pkg-config
        gnupg
        sdl3
        sdl3-ttf
        sdl3-image
        sdl3-mixer
        sdl3-shadercross
        ripgrep
        fd
        fzf
        unzip
        cmake
        libtool
        gnumake
        mise
        uv
        tree-sitter
        turso-cli
        pkgsCross.riscv64-embedded.buildPackages.gcc
        pkgsCross.riscv64-embedded.buildPackages.gdb
        # (callPackage ./derivations/lpm.nix { })
      ];

    env = {
      _JAVA_AWT_WM_NONREPARENTING = "1";
      NIXOS_OZONE_WL = "1";
      MISE_ALL_COMPILE = "false";
      EDITOR = "nvim";
      VISUAL = "nvim";
    };

    # 追加額外的沙箱 bashrc（會與 bashHistory preset 合併）
    shell.bashrc = ''
      command -v mise >/dev/null && eval "$(mise activate bash)"
    '';

    # 傳遞給內部 Home Manager（app/、stylix.nix）的額外 specialArgs
    homeManager.extraSpecialArgs = {
      inherit inputs pkgs-unstable username;
    };

    # 內部 Home Manager 設定：沿用原本的 app/ 與 stylix.nix
    hm.imports = [
      # ./app
      # ./stylix.nix
    ];
  };
}
