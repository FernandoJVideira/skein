# skein-core for Nix. The build runs its tests.
{ buildGoModule, lib, makeWrapper, sqlite }:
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

  # skein-core reads OpenCode's database with sqlite3. After what is in PATH, so that a system's own wins.
  nativeBuildInputs = [ makeWrapper ];
  nativeCheckInputs = [ sqlite ];
  postInstall = ''
    wrapProgram $out/bin/skein-core --suffix PATH : ${lib.makeBinPath [ sqlite ]}
  '';

  meta = {
    description = "Starts coding agents with the notes that match a task";
    mainProgram = "skein-core";
  };
}
