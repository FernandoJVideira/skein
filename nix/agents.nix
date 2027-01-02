# The coding agents both systems can install: client name to Nixpkgs attribute, all from nixpkgs-unstable.
rec {
  table = {
    agy = "antigravity-cli";
    claude-code = "claude-code";
    codex = "codex";
    copilot = "github-copilot-cli";
    crush = "crush";
    cursor-agent = "cursor-cli";
    grok = "grok-build"; # xAI's own; grok-cli is another project
    muse = "muse-code";
    omp = "omp";
    opencode = "opencode";
    pi = "pi-coding-agent";
  };

  names = builtins.attrNames table;

  # The only unfree packages taken from nixpkgs-unstable.
  unfree = [
    "antigravity-cli"
    "claude-code"
    "crush"
    "cursor-cli"
    "github-copilot-cli"
    "grok-build"
    "muse-code"
  ];

  # `pkgs.skeinAgents.<client name>`. On the Mac also Herdr, which only it can choose.
  overlay =
    nixpkgs-unstable: final: prev:
    let
      unstable = import nixpkgs-unstable {
        inherit (final.stdenv.hostPlatform) system;
        config.allowUnfreePredicate = pkg: builtins.elem (final.lib.getName pkg) unfree;
      };
      agents = builtins.mapAttrs (_: attr: unstable.${attr}) table;
      # The same package with its programs wrapped. `meta` stays, so it still says whether it is unfree.
      wrap =
        package: programs: args:
        final.symlinkJoin {
          inherit (package) pname version;
          paths = [ package ];
          nativeBuildInputs = [ final.makeWrapper ];
          postBuild = final.lib.concatMapStrings (
            program: "wrapProgram $out/bin/${program} ${args}\n"
          ) programs;
        }
        // {
          inherit (package) meta;
        };
      # Nix updates the agents, so their own updaters are off. Nixpkgs does this itself for some of the others.
      quiet = agents // {
        agy = wrap agents.agy [ "agy" ] "--set-default AGY_CLI_DISABLE_AUTO_UPDATE true";
        codex = wrap agents.codex [ "codex" ] "--add-flags '-c check_for_update_on_startup=false'";
        cursor-agent = wrap agents.cursor-agent [ "cursor-agent" ] "--add-flags --disable-auto-update";
        grok = wrap agents.grok [ "grok" "agent" ] "--set-default GROK_DISABLE_AUTOUPDATER 1";
      };
    in
    {
      skeinAgents =
        quiet
        // final.lib.optionalAttrs final.stdenv.hostPlatform.isDarwin {
          # Stable: nixpkgs-unstable's Herdr does not build for this Mac (its Zig fails) and is not in the cache.
          inherit (final) herdr;

          # Nix's Claude Code trusts only the certificates of macOS itself plus those in NIX_SSL_CERT_FILE. A shell sets
          # that variable, but an app opened from the Dock (T3 Code) does not, and then Claude cannot reach its API. This
          # wrapper adds the certificates that come with Claude, which is also what Claude does outside Nix.
          claude-code = wrap agents.claude-code [
            "claude"
          ] "--set-default CLAUDE_CODE_CERT_STORE bundled,system";
        };
    };
}
