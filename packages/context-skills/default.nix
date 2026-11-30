# The command that regenerates the Primary workspace skill directories from
# the main of psyche-belief, mind-belief and field-belief as it stands.
# It reads no flake input: a landing on main is the only thing that moves it.
{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "context-skills-regenerate";
  runtimeInputs = [
    pkgs.babashka
    pkgs.coreutils
    pkgs.git
    pkgs.openssh
    pkgs.python3
    pkgs.util-linux
  ];
  excludeShellChecks = [ "SC2086" ];
  text = ''
    export GENERATOR=${./generate.clj}
    export RECONCILER=${./reconcile-skills.py}
    ${builtins.readFile ./regenerate.sh}
  '';
  passthru.reconciler = ./reconcile-skills.py;
  passthru.generator = ./generate.clj;
  passthru.surfaces = [
    ".claude/skills"
    ".agents/skills"
    ".pi/skills"
    ".opencode/skills"
  ];
}
