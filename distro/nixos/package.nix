# The runtime tree keeps its original layout for scripts that locate siblings.
{
  stdenvNoCC,
  makeWrapper,
  lib,
  bash,
  coreutils,
  findutils,
  gawk,
  gnugrep,
  gnused,
  jq,
  gum,
  src,
  version,
}:
stdenvNoCC.mkDerivation {
  pname = "skein";
  inherit src version;
  nativeBuildInputs = [ makeWrapper ];
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    root="$out/share/skein"
    mkdir -p "$out/bin" "$root/distro"
    cp -R applications bin completions config default lib libexec migrations themes \
      LICENSE logo.txt icon.txt "$root/"
    cp -R distro/nixos "$root/distro/"
    printf '%s\n' "$version" > "$root/version"

    # A symlink in the system profile would make BASH_SOURCE point outside Skein.
    for command in "$root"/bin/*; do
      makeWrapper "$command" "$out/bin/$(basename "$command")" \
        --prefix PATH : ${
          lib.makeBinPath [
            bash
            coreutils
            findutils
            gawk
            gnugrep
            gnused
            jq
            gum
          ]
        }
    done
    runHook postInstall
  '';
  meta.platforms = lib.platforms.linux;
}
