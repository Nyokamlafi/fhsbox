{ defaultHomeManager }:
{
  imports = [
    (import ./options.nix { inherit defaultHomeManager; })
    ./hm.nix
    ./integrations.nix
    ./presets.nix
    ./sandbox.nix
  ];
}
