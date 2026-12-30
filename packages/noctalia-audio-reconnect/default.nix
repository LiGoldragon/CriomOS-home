{ pkgs, inputs, ... }:
let
  pinned = inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
# Port the upstream 5.2.0 PipeWire and mixer reconnection changes to the
# locked shell, without upgrading its settings/plugins or launch path.
# The consumer selects this output explicitly; nothing enables it by default.
pinned.overrideAttrs (previous: {
  version = "${previous.version}+audio-reconnect+wifi-agent+lockscreen-policy";
  patches = (previous.patches or [ ]) ++ [
    ./reconnect.patch
    # The log names every program that blocks idle through logind.
    ./logind-idle-holder-names.patch
    # Follow NetworkManager restarts and surface its Wi-Fi password requests.
    ./noctalia-22ab9a4d-re-register-agent.patch
    ./noctalia-open-network-panel.patch
    ./lockscreen-session-buttons.patch
  ];
})
