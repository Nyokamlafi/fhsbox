{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.fhsbox;
  home = lib.removeSuffix "/" cfg.home;
  root = lib.removeSuffix "/" cfg.root;
  isRootInHome = lib.hasPrefix "${home}/" "${root}/";
  dataHome = "${root}/home";
  keepDir = "${root}/keep";
  sharedDir = "${root}/shared";
  profileDir = "${home}/.nix-profile";

  q = lib.escapeShellArg;
  cu = "${pkgs.coreutils}/bin";

  bindEach =
    flag: paths:
    lib.concatMap (p: [
      flag
      "${home}/${p}"
      "${home}/${p}"
    ]) paths;

  symlinkBinds = lib.concatLists (
    lib.mapAttrsToList (rel: target: [
      "--symlink"
      target
      "${home}/${rel}"
    ]) cfg.symlinks
  );

  # host.layered：主機版本唯讀掛在 ~/.host/<路徑>
  hostLayer = p: "${home}/.host/${p}";
  layeredBinds = lib.concatMap (p: [
    "--ro-bind-try"
    "${home}/${p}"
    (hostLayer p)
  ]) (lib.attrNames cfg.host.layered);

  layeredStubs = lib.concatStrings (
    lib.mapAttrsToList (p: line: ''
      f=${q "${dataHome}/${p}"}
      if [ ! -s "$f" ]; then
        ${cu}/mkdir -p "$(${cu}/dirname "$f")"
        printf '%s\n' \
          ${q "# Managed by ${cfg.name}: includes host config; safe to append below"} \
          ${q (lib.replaceStrings [ "@host@" ] [ (hostLayer p) ] line)} > "$f"
      fi
    '') cfg.host.layered
  );

  # 保留區：短的先掛，避免父目錄覆蓋子目錄
  keepSorted = lib.sort (a: b: lib.stringLength a < lib.stringLength b) cfg.keep;
  keepBinds = lib.concatMap (p: [
    "--bind"
    "${keepDir}/${p}"
    "${home}/${p}"
  ]) keepSorted;

  keepAdopt = lib.concatMapStrings (p: ''
    k=${q "${keepDir}/${p}"} h=${q "${dataHome}/${p}"}
    if [ ! -e "$k" ] && [ ! -L "$k" ]; then
      ${cu}/mkdir -p "$(${cu}/dirname "$k")"
      if [ -d "$h" ] && [ ! -L "$h" ]; then
        ${cu}/mv "$h" "$k" && echo ${q "${cfg.name}: moved ~/${p} into keep directory"} >&2
      else
        ${cu}/mkdir -p "$k"
      fi
    elif [ ! -d "$k" ]; then
      echo ${q "${cfg.name}: ${keepDir}/${p} is not a directory (programs.fhsbox.keep only supports directories)"} >&2
      exit 1
    fi
  '') keepSorted;

  # 同步內部 home-manager 產生的設定檔 symlink
  homeFiles = cfg.hmConfig.home-files;
  stampValue = "${homeFiles} ${lib.concatStringsSep "," keepSorted}";
  homeFilesSync = ''
    stamp=${q "${dataHome}/.local/state/${cfg.name}/home-files"}
    manifest=${q "${keepDir}/.${cfg.name}/home-files.list"}
    if [ "$(${cu}/cat "$stamp" 2>/dev/null)" != ${q stampValue} ] || [ ! -f "$manifest" ]; then
      (
      set -eo pipefail
      gen=${homeFiles}
      base_for() {
        case "$1" in
          ${
            lib.concatMapStrings (p: "${q p}|${q p}/*) printf '%s' ${q keepDir} ;;\n          ") keepSorted
          }*) printf '%s' ${q dataHome} ;;
        esac
      }
      new=$(${cu}/mktemp)
      (cd "$gen" && ${pkgs.findutils}/bin/find . -mindepth 1 \( -type l -o -type f \) -printf '%P\n') \
        | ${cu}/sort > "$new"
      if [ -f "$manifest" ]; then
        ${cu}/comm -23 "$manifest" "$new" | while IFS= read -r rel; do
          d="$(base_for "$rel")/$rel"
          case "$(${cu}/readlink "$d" 2>/dev/null)" in /nix/store/*) ${cu}/rm -f "$d" ;; esac
        done
      fi
      while IFS= read -r rel; do
        d="$(base_for "$rel")/$rel"
        ${cu}/mkdir -p "$(${cu}/dirname "$d")"
        if [ -e "$d" ] && [ ! -L "$d" ]; then
          ${cu}/mv "$d" "$d.${cfg.name}-backup"
          echo "${cfg.name}: ~/$rel already exists; moved to $d.${cfg.name}-backup" >&2
        fi
        ${cu}/ln -sfn "$gen/$rel" "$d"
      done < "$new"
      ${cu}/mkdir -p "$(${cu}/dirname "$manifest")" "$(${cu}/dirname "$stamp")"
      ${cu}/mv "$new" "$manifest"
      printf '%s\n' ${q stampValue} > "$stamp"
      )
      [ $? -eq 0 ] || echo "${cfg.name}: failed to sync hm files; will retry on next launch" >&2
    fi
  '';

  hasBashrc = cfg.shell.bashrc != "";
  bashrcFile = pkgs.writeText "${cfg.name}.bashrc" cfg.shell.bashrc;
  bashrcPath = "${home}/.host/${cfg.name}.bashrc";
  bashrcLine = "[ -r ${bashrcPath} ] && . ${bashrcPath}";

  lockFile = "${keepDir}/.${cfg.name}/lock";

  fhs = pkgs.buildFHSEnv (
    {
      name = cfg.name;
      targetPkgs = cfg.packages;
      extraOutputsToInstall = cfg.extraOutputsToInstall;
      runScript = pkgs.writeShellScript "${cfg.name}-exec" ''exec "$@"'';
      profile = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (k: v: "export ${k}=${q v}") cfg.env
        ++ [
          "unset __HM_SESS_VARS_SOURCED"
          ". ${cfg.hmConfig.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
        ]
        ++ lib.optional (cfg.path != [ ]) "export PATH=${lib.concatStringsSep ":" cfg.path}:$PATH"
        ++ [
          ''case ":$PATH:" in *":${profileDir}/bin:"*) ;; *) export PATH="$PATH:${profileDir}/bin" ;; esac''
          ''case ":''${XDG_DATA_DIRS:-}:" in *":${profileDir}/share:"*) ;; *) export XDG_DATA_DIRS="${profileDir}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}" ;; esac''
          "export ${cfg.envMarker}=1"
        ]
        ++ lib.optional (cfg.extraProfile != "") cfg.extraProfile
      );

      extraBwrapArgs =
        [
          "--bind"
          dataHome
          home
        ]
        ++ symlinkBinds
        ++ keepBinds
        ++ lib.optionals (isRootInHome && cfg.host.sharedDirs != [ ]) [
          "--bind"
          sharedDir
          sharedDir
        ]
        ++ layeredBinds
        ++ lib.optionals hasBashrc [
          "--ro-bind"
          "${bashrcFile}"
          bashrcPath
        ]
        ++ [
          "--ro-bind"
          "${sandboxProfile}"
          profileDir
        ]
        ++ bindEach "--ro-bind-try" cfg.host.readOnly
        ++ bindEach "--bind-try" cfg.host.shared
        ++ cfg.extraBwrapArgs;
    }
    // lib.optionalAttrs (cfg.multiPkgs != null) {
      inherit (cfg) multiPkgs;
    }
  );

  sharedDirsLink = lib.concatMapStrings (p: ''
    t=${q "${sharedDir}/${p}"}
    ${cu}/mkdir -p "$t"
    for l in ${q "${home}/${p}"} ${q "${dataHome}/${p}"}; do
      if [ -L "$l" ]; then
        [ "$(${cu}/readlink "$l")" = "$t" ] || ${cu}/ln -sfn "$t" "$l"
        continue
      fi
      if [ -d "$l" ]; then
        if [ -n "$(${cu}/ls -A "$l")" ]; then
          ${pkgs.findutils}/bin/find "$l" -mindepth 1 -maxdepth 1 -exec ${cu}/mv -n -t "$t" -- {} +
          echo "${cfg.name}: merged files from $l into $t" >&2
        fi
        if ! ${cu}/rmdir "$l" 2>/dev/null; then
          echo "${cfg.name}: $l still has conflicting files not overwritten in $t; resolve manually to convert to symlink" >&2
          continue
        fi
      fi
      ${cu}/mkdir -p "$(${cu}/dirname "$l")" && ${cu}/ln -s "$t" "$l"
    done
  '') cfg.host.sharedDirs;

  enter = pkgs.writeShellScript "${cfg.name}-enter" (
    ''
      ${cu}/mkdir -p ${q dataHome} ${q (dirOf lockFile)}
      exec 9>${q lockFile}
      ${pkgs.util-linux}/bin/flock 9
    ''
    + keepAdopt
    + homeFilesSync
    + layeredStubs
    + lib.concatMapStrings (p: ''
      f=${q "${dataHome}/${p}"}
      [ -e "$f" ] || { ${cu}/mkdir -p "$(${cu}/dirname "$f")" && : > "$f"; }
    '') cfg.ensureFiles
    + sharedDirsLink
    + lib.optionalString (hasBashrc && cfg.shell.injectBashrc) ''
      f=${q "${dataHome}/.bashrc"}
      ${pkgs.gnugrep}/bin/grep -qxF ${q bashrcLine} "$f" 2>/dev/null \
        || printf '%s\n' ${q bashrcLine} >> "$f"
    ''
    + ''
      exec 9>&-
      cd -P . 2>/dev/null || cd /
      exec ${fhs}/bin/${cfg.name} "$@"
    ''
  );

  binOf = pkg: pkg.meta.mainProgram or (pkg.pname or null);
  isExposed =
    pkg:
    let
      bin = binOf pkg;
      pname = pkg.pname or "";
    in
    bin != null && !(lib.elem bin cfg.exclude) && !(lib.elem pname cfg.exclude);

  exposedPackages = lib.filter isExposed cfg.hmConfig.home.packages;

  innerTools = lib.optionals cfg.commands.enable [
    (pkgs.writeShellScriptBin cfg.commands.shell ''exec ${q cfg.shell.executable} "$@"'')
    (pkgs.writeShellScriptBin cfg.commands.run ''exec "$@"'')
    (pkgs.writeShellScriptBin cfg.commands.reset ''
      echo ${q "${cfg.commands.reset}: must be run from the host terminal (currently inside ${cfg.name})"} >&2
      exit 1
    '')
  ];

  # 排除本模組放進主機 home.packages 的衍生以避免與 hostLook 形成循環依賴
  ownNames = [
    cfg.commands.shell
    cfg.commands.run
    cfg.commands.reset
    "${cfg.name}-launchers"
    "${cfg.name}-desktop"
  ];

  hostLook = pkgs.buildEnv {
    name = "${cfg.name}-host-look";
    paths = lib.filter (p: !(lib.elem (p.name or "") ownNames)) config.home.packages;
    pathsToLink = cfg.host.inheritLook.pathsToLink;
    ignoreCollisions = true;
  };

  sandboxProfile = pkgs.buildEnv {
    name = "${cfg.name}-profile";
    paths =
      innerTools
      ++ lib.optional cfg.desktop.enable exportedDesktop
      ++ lib.optional cfg.host.inheritLook.enable hostLook
      ++ cfg.hmConfig.home.packages;
    pathsToLink = [
      "/bin"
      "/share"
      "/lib/X11/fonts"
      "/etc"
    ];
    ignoreCollisions = true;
  };

  hostLaunchers = pkgs.runCommand "${cfg.name}-launchers" { } (
    ''
      mkdir -p "$out/bin"
    ''
    + lib.concatMapStrings (
      pkg:
      let
        bin = binOf pkg;
        exe = "${pkg}/bin/${bin}";
      in
      ''
        if [ -x ${q exe} ]; then
          printf '%s\n' \
            '#!/bin/sh' \
            ${q ''[ -n "''${${cfg.envMarker}:-}" ] && exec ${exe} "$@"''} \
            ${q ''exec ${enter} ${exe} "$@"''} \
            > "$out/bin/"${q bin}
          chmod +x "$out/bin/"${q bin}
        fi
      ''
    ) exposedPackages
  );

  shellCmd = pkgs.writeShellScriptBin cfg.commands.shell ''
    [ -n "''${${cfg.envMarker}:-}" ] && exec ${q cfg.shell.executable} "$@"
    exec ${enter} ${q cfg.shell.executable} "$@"
  '';

  runCmd = pkgs.writeShellScriptBin cfg.commands.run ''
    [ $# -gt 0 ] || { echo ${q "Usage: ${cfg.commands.run} <command> [args...]"} >&2; exit 2; }
    [ -n "''${${cfg.envMarker}:-}" ] && exec "$@"
    exec ${enter} "$@"
  '';

  resetCmd = pkgs.writeShellScriptBin cfg.commands.reset ''
    set -u
    home=${q dataHome}
    prev="$home.prev"
    force=0 mode=reset
    for a in "$@"; do
      case "$a" in
        --force) force=1 ;;
        --undo) mode=undo ;;
        --purge) mode=purge ;;
        *)
          echo ${q "Usage: ${cfg.commands.reset} [--undo | --purge] [--force]"} >&2
          echo "  (no args) reset sandbox HOME; previous saved at $prev" >&2
          echo "  --undo    swap $prev back with current HOME" >&2
          echo "  --purge   permanently delete $prev" >&2
          echo "  --force   proceed even if sandbox processes are running" >&2
          echo ${q "Keep directory (${keepDir}) is never affected."} >&2
          exit 2 ;;
      esac
    done
    if [ -n "''${${cfg.envMarker}:-}" ]; then
      echo ${q "${cfg.commands.reset}: must be run from the host terminal (currently inside ${cfg.name})"} >&2
      exit 1
    fi

    if [ "$mode" != purge ] && [ "$force" = 0 ]; then
      running=""
      for e in /proc/[0-9]*/environ; do
        [ -O "$e" ] || continue
        if ${cu}/tr '\0' '\n' 2>/dev/null < "$e" | ${pkgs.gnugrep}/bin/grep -qx ${q "${cfg.envMarker}=1"}; then
          pid=''${e#/proc/}; pid=''${pid%/environ}
          running="$running $(${cu}/cat "/proc/$pid/comm" 2>/dev/null)($pid)"
        fi
      done
      if [ -n "$running" ]; then
        echo ${q "${cfg.commands.reset}: sandbox processes are still running; close them or pass --force:"} >&2
        echo " $running" | ${cu}/fold -s -w 100 >&2
        exit 1
      fi
    fi

    ${cu}/mkdir -p ${q (dirOf lockFile)}
    exec 9>${q lockFile}
    ${pkgs.util-linux}/bin/flock 9

    case "$mode" in
      reset)
        if [ ! -d "$home" ]; then echo ${q "${cfg.commands.reset}:"} "$home does not exist; nothing to reset"; exit 0; fi
        ${cu}/rm -rf -- "$prev" || exit 1
        ${cu}/mv -- "$home" "$prev" || exit 1
        echo "Reset complete. Previous HOME moved to $prev (use ${cfg.commands.reset} --undo to restore or --purge to delete)."
        ;;
      undo)
        if [ ! -d "$prev" ]; then echo ${q "${cfg.commands.reset}:"} "no previous HOME ($prev does not exist)" >&2; exit 1; fi
        swap="$home.swap"
        ${cu}/rm -rf -- "$swap"
        if [ -d "$home" ]; then ${cu}/mv -- "$home" "$swap" || exit 1; fi
        ${cu}/mv -- "$prev" "$home" || exit 1
        if [ -d "$swap" ]; then ${cu}/mv -- "$swap" "$prev"; fi
        echo "Restored previous HOME."
        ;;
      purge)
        ${cu}/rm -rf -- "$prev" && echo "Deleted $prev"
        ;;
    esac
  '';

  exportDesktop = pkgs.writeShellScript "${cfg.name}-export-desktop" ''
    set -eu
    pkg=$1 out=$2
    shift 2

    mkdir -p "$out/share/applications"

    esc() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|#/]/\\&/g'; }
    B="(^Exec=|[[:space:]\"'=])"
    E="(\$|[[:space:]\"'])"

    if [ -d "$pkg/share/icons" ]; then
      cp -rsLf "$pkg/share/icons" "$out/share/"
      chmod -R u+w "$out/share/icons"
      find "$out/share/icons" \( -name icon-theme.cache -o -name index.theme \) -delete
    fi

    for f in "$pkg"/share/applications/*.desktop; do
      [ -e "$f" ] || continue
      tmp=$(mktemp)
      sed -E '/^(TryExec|DBusActivatable)=/d' "$f" > "$tmp"

      keep=0
      for bin in "$@"; do
        b=$(esc "$bin")
        for _ in 1 2; do
          sed -E -i "/^Exec=/ s#$B(/nix/store/[^[:space:]\"'=]+/bin/)?$b$E#\\1$bin\\3#g" "$tmp"
        done
        grep -Eq "^Exec=(.*[[:space:]\"'=])?$b$E" "$tmp" && keep=1
      done
      [ "$keep" = 1 ] || { rm -f "$tmp"; continue; }

      icon=$(sed -n 's/^Icon=//p' "$tmp" | head -n1)
      case "$icon" in
        "" | /*) ;;
        *)
          if [ -z "$(find "$pkg/share/icons" -name "$icon.*" -regextype posix-extended \
                -regex '.*/(scalable|(16|22|24|32|36|48|64|72|96|128|192|256|512)x[0-9]+(@[0-9]+x?)?)/.*' \
                2>/dev/null | head -n1)" ]; then
            for ext in svg png xpm; do
              if [ -e "$pkg/share/pixmaps/$icon.$ext" ]; then
                sed -i "s#^Icon=$(esc "$icon")\$#Icon=$pkg/share/pixmaps/$icon.$ext#" "$tmp"
                break
              fi
            done
          fi
          ;;
      esac

      install -m 644 "$tmp" "$out/share/applications/''${f##*/}"
      rm -f "$tmp"
    done
  '';

  exportedDesktop = pkgs.runCommand "${cfg.name}-desktop" { } (
    ''
      mkdir -p "$out/share/applications"
    ''
    + lib.concatMapStrings (pkg: ''
      ${exportDesktop} ${pkg} "$out" ${q (binOf pkg)}
    '') exposedPackages
  );
in
{
  config = lib.mkIf cfg.enable {
    programs.fhsbox.env.SHELL = lib.mkIf cfg.shell.setShellEnv (lib.mkDefault cfg.shell.executable);

    assertions = [
      {
        assertion = root != "" && root != home;
        message = "programs.fhsbox.root (${cfg.root}) must be a non-empty path distinct from programs.fhsbox.home (${cfg.home}).";
      }
      {
        assertion = !(lib.hasPrefix "${root}/" "${home}/");
        message = "programs.fhsbox.root (${cfg.root}) must not be a parent directory of programs.fhsbox.home (${cfg.home}).";
      }
      {
        assertion =
          !cfg.commands.enable
          || (
            cfg.commands.shell != cfg.commands.run
            && cfg.commands.shell != cfg.commands.reset
            && cfg.commands.run != cfg.commands.reset
          );
        message = "programs.fhsbox.commands.{shell,run,reset} must have distinct names.";
      }
    ];

    home.packages =
      lib.optionals cfg.commands.enable [
        shellCmd
        runCmd
        resetCmd
      ]
      ++ lib.optional cfg.launchers.enable hostLaunchers
      ++ lib.optional cfg.desktop.enable exportedDesktop;
  };
}
