# skein-core for Nix. The build runs its tests.
{ buildGoModule, lib }:
buildGoModule {
  pname = "skein-core";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./go.mod
      ./contract
      (lib.fileset.fileFilter (file: file.hasExt "go") ./.)
    ];
  };
  vendorHash = null; # no dependencies

  meta = {
    description = "Starts coding agents with the notes that match a task";
    mainProgram = "skein-core";
  };
}
