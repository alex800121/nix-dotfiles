{ ... }:
{
  flake.nixosModules.kmscon =
    { pkgs, lib, ... }:
    {
      services.kmscon.enable = true;
      # services.kmscon.hwRender = true;
      services.kmscon.config.font-size = 14;
      services.kmscon.config.font-name = "Hack Nerd Font Mono";
    };
}
