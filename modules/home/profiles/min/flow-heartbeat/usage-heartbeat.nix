{
  writeShellApplication,
  coreutils,
  curl,
  gnused,
  jq,
  codexUsage,
}:
let
  limits = import ./duration-limits.nix;
in
writeShellApplication {
  name = "usage-heartbeat";
  runtimeInputs = [
    coreutils
    curl
    gnused
    jq
    codexUsage
  ];
  text = builtins.replaceStrings
    [ "@maximumBeatMinutes@" "@maximumTimeoutSeconds@" ]
    [ (toString limits.beatMinutes) (toString limits.timeoutSeconds) ]
    (builtins.readFile ./usage-heartbeat.sh);
}
