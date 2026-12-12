{
  config,
  lib,
  ...
}:

let
  cfg = config.programs.fhsbox;

  # 沙箱內部（hm 模組）可用的 fhsbox.* 選項
  fhsboxInnerModule = {
    options.fhsbox = {
      exclude = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "不要從 home.packages 暴露到主機的程式名稱（比對 meta.mainProgram 或 pname）。";
      };

      ensureFiles = lib.mkOption {
        type = lib.types.listOf (lib.types.strMatching "[^/].*");
        default = [ ];
        description = "沙箱 HOME 內一定要存在的檔案（相對於 ~），不存在時建立空檔。";
      };

      keep = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        readOnly = true;
        default = cfg.keep;
        description = "主機端 programs.fhsbox.keep 宣告的保留區清單（唯讀，供 assertions 檢查用）。";
      };
    };
  };

  hmEval = cfg.homeManager.flake.lib.homeManagerConfiguration {
    pkgs = cfg.homeManager.pkgs;
    extraSpecialArgs = cfg.homeManager.extraSpecialArgs;
    modules = [
      fhsboxInnerModule
      (
        {
          home.username = config.home.username;
          home.homeDirectory = cfg.home;
          home.stateVersion = cfg.homeManager.stateVersion;
        }
        // lib.optionalAttrs cfg.homeManager.silentDefaults {
          manual.manpages.enable = lib.mkDefault false;
          news.display = lib.mkDefault "silent";
          xdg.mime.enable = lib.mkDefault false;
          programs.man.enable = lib.mkDefault false;
        }
      )
      cfg.hm
    ];
  };
in
{
  config = lib.mkIf cfg.enable {
    programs.fhsbox = {
      hmConfig = hmEval.config;
      exclude = hmEval.config.fhsbox.exclude;
      ensureFiles = hmEval.config.fhsbox.ensureFiles;
    };

    assertions = hmEval.config.assertions;
    warnings = hmEval.config.warnings;
  };
}
