{ pkgs, inputs, ... }:
let
  pinned = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
# Port the upstream 5.2.0 PipeWire and mixer reconnection changes to the
# locked 5.1.0 shell, without upgrading its settings/plugins or launch path.
# The consumer selects this output explicitly; nothing enables it by default.
pinned.overrideAttrs (previous: {
  version = "${previous.version}+audio-reconnect";
  patches = (previous.patches or [ ]) ++ [
    ./reconnect.patch
    # The log names every program that blocks idle through logind.
    ./logind-idle-holder-names.patch
  ];
})
