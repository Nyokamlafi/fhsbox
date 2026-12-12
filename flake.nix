{
  description = "Reusable FHS application and development sandbox module for Home Manager";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;

      fhsboxModule = import ./modules {
        defaultHomeManager = home-manager;
      };
    in
    {
      homeManagerModules = {
        fhsbox = fhsboxModule;
        default = fhsboxModule;
      };

      checks = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          lib = pkgs.lib;

          evalHm =
            module:
            home-manager.lib.homeManagerConfiguration {
              inherit pkgs;
              modules = [
                self.homeManagerModules.default
                {
                  home = {
                    username = "tester";
                    homeDirectory = "/home/tester";
                    stateVersion = "25.05";
                  };
                }
                module
              ];
            };

          assertNoFailedAssertions =
            name: hmCfg:
            let
              failed = lib.filter (a: !a.assertion) hmCfg.config.assertions;
              messages = lib.concatMapStringsSep "\n" (a: "- ${a.message}") failed;
            in
            if failed != [ ] then throw "${name}: failed assertions:\n${messages}" else hmCfg;

          disabledEval = assertNoFailedAssertions "eval-disabled" (evalHm {
            programs.fhsbox.enable = false;
          });

          minimalEval = assertNoFailedAssertions "eval-minimal" (evalHm {
            programs.fhsbox = {
              enable = true;
              root = "/tmp/fhsbox-minimal";
            };
          });

          rootInHomeEval = assertNoFailedAssertions "eval-root-in-home" (evalHm {
            programs.fhsbox = {
              enable = true;
              root = "/home/tester/.sandbox";
              host.sharedDirs = [ "Downloads" ];
            };
          });

          fullEval = assertNoFailedAssertions "eval-full" (evalHm {
            programs.fhsbox = {
              enable = true;
              name = "dev-fhs";
              envMarker = "DEV_SANDBOX";
              commands.prefix = "dev";
              root = "/tmp/fhsbox-full";
              symlinks.persist = "/persist";
              keep = [ ".config/testapp" ];
              host.sharedDirs = [ "Downloads" ];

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

              homeManager.extraSpecialArgs = {
                pkgs-extra = pkgs;
              };

              hm =
                {
                  config,
                  lib,
                  pkgs-extra,
                  ...
                }:
                {
                  programs.git = {
                    enable = true;
                    settings.user.name = "Tester";
                    settings.user.email = "tester@example.com";
                  };
                  home.packages = [ pkgs-extra.hello ];
                  fhsbox.exclude = [ "git" ];
                  fhsbox.ensureFiles = [ ".gitconfig" ];
                  assertions = [
                    {
                      assertion = lib.elem ".config/testapp" config.fhsbox.keep;
                      message = "expected .config/testapp in config.fhsbox.keep";
                    }
                    {
                      assertion = lib.elem ".local/state/bash" config.fhsbox.keep;
                      message = "expected .local/state/bash from bashHistory preset in config.fhsbox.keep";
                    }
                  ];
                };
            };
          });

          findPkg =
            name: pkgList:
            lib.findFirst (p: (p.name or "") == name) (throw "package ${name} not found in home.packages")
              pkgList;
        in
        {
          eval-disabled =
            let
              names = map (p: p.name or "") disabledEval.config.home.packages;
              fhsboxNames = [
                "fhsbox-shell"
                "fhsbox-run"
                "fhsbox-reset"
                "fhsbox-launchers"
                "fhsbox-desktop"
              ];
            in
            pkgs.runCommand "fhsbox-check-disabled" { } (
              assert lib.all (n: !(lib.elem n names)) fhsboxNames;
              ''
                echo "disabled evaluation passed" > "$out"
              ''
            );

          eval-minimal =
            let
              pkgsList = minimalEval.config.home.packages;
              shellPkg = findPkg "fhsbox-shell" pkgsList;
              runPkg = findPkg "fhsbox-run" pkgsList;
              resetPkg = findPkg "fhsbox-reset" pkgsList;
              launchersPkg = findPkg "fhsbox-launchers" pkgsList;
              desktopPkg = findPkg "fhsbox-desktop" pkgsList;
            in
            pkgs.runCommand "fhsbox-check-minimal" { } ''
              set -eu
              test -x ${shellPkg}/bin/fhsbox-shell
              test -x ${runPkg}/bin/fhsbox-run
              test -x ${resetPkg}/bin/fhsbox-reset
              test -d ${launchersPkg}/bin
              test -d ${desktopPkg}/share/applications
              grep -q 'FHSBOX' ${shellPkg}/bin/fhsbox-shell
              grep -q 'FHSBOX=1' ${resetPkg}/bin/fhsbox-reset
              echo "minimal check passed" > "$out"
            '';

          eval-full =
            let
              cfg = fullEval.config.programs.fhsbox;
              pkgsList = fullEval.config.home.packages;
              shellPkg = findPkg "dev-shell" pkgsList;
              runPkg = findPkg "dev-run" pkgsList;
              resetPkg = findPkg "dev-reset" pkgsList;
              launchersPkg = findPkg "dev-fhs-launchers" pkgsList;
              desktopPkg = findPkg "dev-fhs-desktop" pkgsList;
            in
            pkgs.runCommand "fhsbox-check-full" { } (
              assert cfg.hmConfig.home.sessionVariables.DOCKER_HOST == "unix://\${XDG_RUNTIME_DIR}/podman/podman.sock";
              assert lib.hasInfix "SSH_AUTH_SOCK" cfg.hmConfig.home.sessionVariablesExtra;
              assert lib.elem ".local/state/bash" cfg.keep;
              assert lib.elem ".gitconfig" cfg.ensureFiles;
              assert lib.elem "git" cfg.exclude;
              assert cfg.host.layered.".ssh/config" == "Include @host@";
              ''
                set -eu
                test -x ${shellPkg}/bin/dev-shell
                test -x ${runPkg}/bin/dev-run
                test -x ${resetPkg}/bin/dev-reset
                test -x ${launchersPkg}/bin/hello
                test ! -e ${launchersPkg}/bin/git
                test -d ${desktopPkg}/share/applications
                grep -q 'DEV_SANDBOX' ${shellPkg}/bin/dev-shell
                grep -q 'DEV_SANDBOX=1' ${resetPkg}/bin/dev-reset
                echo "full check passed" > "$out"
              ''
            );

          eval-root-in-home =
            let
              pkgsList = rootInHomeEval.config.home.packages;
              shellPkg = findPkg "fhsbox-shell" pkgsList;
            in
            pkgs.runCommand "fhsbox-check-root-in-home" { } ''
              set -eu
              enter=$(sed -n 's|^exec \(/nix/store/[^ ]*-fhsbox-enter\) .*|\1|p' ${shellPkg}/bin/fhsbox-shell)
              test -x "$enter"
              fhs=$(sed -n 's|^exec \(/nix/store/[^ ]*\)/bin/fhsbox .*|\1|p' "$enter")
              test -x "$fhs/bin/fhsbox"
              tr '\n' ' ' < "$fhs/bin/fhsbox" | grep -Eq -- '--bind[[:space:]]+/home/tester/\.sandbox/shared[[:space:]]+/home/tester/\.sandbox/shared'
              echo "root-in-home check passed" > "$out"
            '';
        }
      );
    };
}
