# The AI choices both systems have.
{ config, lib, ... }:
{
  options.skein.ai = {
    enable = lib.mkEnableOption "Skein AI integration without installing an agent";

    clients = lib.mkOption {
      type = lib.types.listOf (lib.types.enum (import ./agents.nix).names);
      default = [ ];
      description = "Agent apps to install. Turning ai.enable off leaves them installed.";
    };
  };

  # What this system really has, for `skein-ai`.
  config.environment.etc."skein/clients".text = lib.concatMapStrings (client: "${client}\n") (
    lib.sort builtins.lessThan (lib.unique config.skein.ai.clients)
  );
}
