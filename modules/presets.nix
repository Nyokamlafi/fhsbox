{
  config,
  lib,
  ...
}:

let
  cfg = config.programs.fhsbox;
in
{
  config = lib.mkIf cfg.enable {
    programs.fhsbox = lib.mkMerge [
      (lib.mkIf cfg.presets.desktopHost.enable {
        host = {
          readOnly = [
            ".config/mimeapps.list"
            ".config/gtk-3.0"
            ".config/gtk-4.0"
            ".config/fontconfig"
            ".local/share/fonts"
            ".icons"
            ".config/dconf"
          ];
          shared = [
            "Desktop"
            "Documents"
            "Music"
            "Pictures"
            "Videos"
          ];
        };
      })

      (lib.mkIf cfg.presets.sshConfig.enable {
        host = {
          shared = [ ".ssh/known_hosts" ];
          layered.".ssh/config" = lib.mkDefault "Include @host@";
        };
      })

      (lib.mkIf cfg.presets.desktopLibs.enable {
        packages =
          p: with p; [
            # 動態連結與預編譯二進位檔常用基礎函式庫（LSP、Electron、GUI、音訊、金鑰圈）
            stdenv.cc.cc.lib
            zlib
            openssl
            icu
            krb5
            nspr
            nss
            atk
            cups
            at-spi2-atk
            at-spi2-core
            libdrm
            libxcomposite
            libxdamage
            libxfixes
            libxcb
            libxext
            libxrender
            libxtst
            alsa-lib
            libpulseaudio
            libsecret
            glib
            libxkbcommon
            wayland
            vulkan-loader
            libGL
            libx11
            libxcursor
            libxrandr
            libxi
            fontconfig
            freetype
            expat
            linux-pam
            wl-clipboard
          ];
      })

      (lib.mkIf cfg.presets.userPaths.enable {
        env.npm_config_prefix = lib.mkDefault "${cfg.home}/.local";
        path = [
          "$HOME/.local/bin"
          "$HOME/.cargo/bin"
          "$HOME/go/bin"
          "$HOME/.bun/bin"
          "$HOME/.deno/bin"
          "$HOME/.local/share/mise/shims"
        ];
      })

      (lib.mkIf cfg.presets.bashHistory.enable {
        keep = [ ".local/state/bash" ];
        shell.bashrc = ''
          PS1='\[\e[1;35m\][${cfg.name}]\[\e[0m\] \[\e[1;34m\]\w\[\e[0m\] \$ '

          HISTFILE=~/.local/state/bash/history
          HISTSIZE=50000
          HISTFILESIZE=100000
          HISTCONTROL=ignoreboth
          shopt -s histappend
        '';
      })
    ];
  };
}
