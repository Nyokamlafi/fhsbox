{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.fhsbox;

  # xdg-open：URL 與自訂 scheme 交給主機的 portal，本地檔案維持由 xdg-utils 處理
  xdgOpenPortal = pkgs.writeShellScriptBin "xdg-open" ''
    case "$1" in
      file:*) ;;
      *:*)
        [ -e "$1" ] || exec ${pkgs.glib}/bin/gdbus call --session \
          --dest org.freedesktop.portal.Desktop \
          --object-path /org/freedesktop/portal/desktop \
          --method org.freedesktop.portal.OpenURI.OpenURI \
          "" "$1" "{}" >/dev/null ;;
    esac
    exec ${pkgs.xdg-utils}/bin/xdg-open "$@"
  '';

  # 沙箱內因 bwrap 設定 no_new_privs 無法建立 user namespace，改透過 --remote 連主機 podman.sock
  podmanRemote =
    name:
    pkgs.writeShellScriptBin name ''
      exec ${pkgs.podman}/bin/podman --remote "$@"
    '';
in
{
  config = lib.mkIf cfg.enable {
    programs.fhsbox = lib.mkMerge [
      (lib.mkIf cfg.integrations.xdgOpenPortal.enable {
        # 放最前面以蓋過 FHS 與主機的 xdg-open
        path = lib.mkBefore [ "${xdgOpenPortal}/bin" ];
      })

      (lib.mkIf cfg.integrations.podman.enable {
        packages =
          _:
          [ (podmanRemote "podman") ]
          ++ lib.optional cfg.integrations.podman.dockerAlias (podmanRemote "docker");

        hm = {
          home.sessionVariables.DOCKER_HOST = "unix://${cfg.integrations.podman.socketPath}";
        };
      })

      (lib.mkIf cfg.integrations.sshAgent.enable {
        hm = {
          home.sessionVariablesExtra = ''
            if [ -z "''${SSH_AUTH_SOCK:-}" ]; then
              for s in ${lib.concatMapStringsSep " " lib.escapeShellArg cfg.integrations.sshAgent.sockets}; do
                if [ -S "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$s" ]; then
                  export SSH_AUTH_SOCK="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$s"
                  break
                fi
              done
            fi
          '';
        };
      })
    ];
  };
}
