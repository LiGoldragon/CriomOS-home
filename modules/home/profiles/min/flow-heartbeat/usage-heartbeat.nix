{
  writeShellApplication,
  coreutils,
  curl,
  gnused,
  jq,
  codexUsage,
}:
writeShellApplication {
  name = "usage-heartbeat";
  runtimeInputs = [
    coreutils
    curl
    gnused
    jq
    codexUsage
  ];
  text = builtins.readFile ./usage-heartbeat.sh;
}
