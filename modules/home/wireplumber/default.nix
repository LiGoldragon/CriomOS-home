{
  lib,
  horizon,
  user,
  ...
}:
let
  audioOutputOwner = horizon.node.mediaCenter.audioOutputOwner or null;
  fragment = ./90-criomos-outputs-owner.conf;
in
{
  config = lib.mkIf (audioOutputOwner != null && user.name != audioOutputOwner) {
    xdg.configFile."wireplumber/wireplumber.conf.d/${builtins.baseNameOf fragment}".source = fragment;
  };
}
