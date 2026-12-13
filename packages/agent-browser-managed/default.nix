{ pkgs, inputs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;
  browserPackages = import inputs.browser-tools-nixpkgs {
    inherit system;
    config.allowUnfreePredicate = pkg: pkgs.lib.getName pkg == "google-chrome";
  };
  inherit (browserPackages) agent-browser google-chrome;
  settings = builtins.fromJSON (builtins.readFile ./browser.json);
  name = "agent-browser-managed";
  plan = pkgs.writeText "agent-browser-plan.json" (builtins.toJSON (
    (removeAttrs settings [ "homeSkillTargets" "xdgSkillTarget" ]) // {
      agent = pkgs.lib.getExe agent-browser;
      chrome = pkgs.lib.getExe google-chrome;
      config = pkgs.writeText "agent-browser.json" (builtins.toJSON { noWebmcp = true; });
    }
  ));
in
assert agent-browser.version == settings.agentBrowserVersion;
pkgs.runCommand "${name}-${agent-browser.version}"
  {
    inherit (agent-browser) version;
    passthru = { inherit agent-browser google-chrome; };
    meta = {
      inherit (agent-browser.meta) platforms;
      mainProgram = "agent-browser";
    };
  }
  ''
    mkdir -p "$out/bin" "$out/libexec"
    cp ${./run.py} "$out/libexec/browser.py"
    for action in run chrome; do
      if [ "$action" = run ]; then executable="$out/bin/agent-browser"; else executable="$out/libexec/chrome"; fi
      cat > "$executable" <<SCRIPT
    #!${pkgs.runtimeShell}
    exec ${pkgs.python3}/bin/python3 -I "$out/libexec/browser.py" ${plan} "$out/libexec/chrome" "$action" "\$@"
    SCRIPT
      chmod +x "$executable"
    done
    ln -s "${agent-browser}/skill-data" "$out/skill-data"
    install -Dm644 ${./skill/SKILL.md} "$out/share/agent-browser/core/SKILL.md"
  ''
