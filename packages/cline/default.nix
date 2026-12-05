# Cline CLI, the published release of github:cline/cline (tags cli-v*), as
# npm ships it: the platform package @cline/cli-linux-<arch>, one Bun
# single-file executable. nixpkgs builds the same release from source
# (pkgs/by-name/cl/cline) but trails it; this follows npm latest.
{ pkgs, ... }:
let inherit (pkgs) lib stdenvNoCC fetchurl; in
stdenvNoCC.mkDerivation (final: {
  pname = "cline";
  version = "3.0.76";
  src = fetchurl (let
    sources = {
      x86_64-linux = { name = "cli-linux-x64"; hash = "sha512-BsRfpyiViEkw/Q3CvxjfS5gzEi1Yf11jZYOQFt7GArvk0WSyd2ufL2SX28C4mnqyR7n7RsBSoNqyyJrqnpla7A=="; };
      aarch64-linux = { name = "cli-linux-arm64"; hash = "sha512-N/TvGn3aIFGxADrnALq6cam0GpH6w8HZkybFzk+qfoSjgJ2TBMTPkPWUOsc/Ciqbg4ZTzS3gcqK6m72TFo+rJQ=="; };
    };
    source = sources.${stdenvNoCC.hostPlatform.system};
  in {
    inherit (source) hash;
    url = "https://registry.npmjs.org/@cline/${source.name}/-/${source.name}-${final.version}.tgz";
  });
  sourceRoot = "package";
  nativeBuildInputs = [ pkgs.makeWrapper ];
  # Bun's single-file release includes a payload at the end of the executable.
  # Preserve the published bytes and select the host's ELF loader in the wrapper.
  dontFixup = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/cline "$out/libexec/cline"
    install -Dm644 THIRD_PARTY_NOTICES.txt "$out/share/doc/cline/THIRD_PARTY_NOTICES.txt"
    # As nixpkgs wraps it: no self-update, and the tools it calls out to,
    # rg for file search, git for checkpoints and worktrees, xdg-open for
    # the dashboard.
    makeWrapper "${pkgs.stdenv.cc.bintools.dynamicLinker}" "$out/bin/cline" \
      --add-flags "$out/libexec/cline" \
      --set CLINE_NO_AUTO_UPDATE 1 \
      --prefix PATH : "${lib.makeBinPath [ pkgs.ripgrep pkgs.gitMinimal pkgs.xdg-utils ]}"
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    # It asks hostname for its device identity.
    export PATH="${pkgs.inetutils}/bin:$PATH"
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    cd "$HOME"
    "$out/bin/cline" --version | grep -F "${final.version}"
  '';
  meta = {
    description = "Cline autonomous coding agent CLI";
    homepage = "https://cline.bot";
    license = lib.licenses.asl20;
    mainProgram = "cline";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
})
