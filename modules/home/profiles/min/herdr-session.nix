# The second graphical session belongs to its owner, not to a daemon.
# Keep the server unit identical, including its inherited PATH. Only
# ordinary clients belong there: a Herdr launcher would select another session.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  data = lib.importJSON ./flow-agent-stack.json;
  place = data.candidatePlace;
  herdr = config.criomosHome.herdr.package;
  runtime = "%t/nexus/${place}";
  clients = pkgs.runCommand "herdr-${place}-clients" { } ''
    mkdir -p "$out/bin"
    ${lib.concatMapStringsSep "\n" (name: ''
      ln -s ${lib.escapeShellArg "${config.home.homeDirectory}/.local/bin/${name}"} "$out/bin/${name}"
    '') (lib.attrValues data.clients)}
  '';
  # The user's herdr configuration, but for the resuming.
  herdrConfiguration = pkgs.runCommand "herdr-${place}.toml" { } ''
    cat ${config.xdg.configFile."herdr/config.toml".source} > $out
    printf '\n[session]\nresume_agents_on_restore = false\n' >> $out
  '';
in
{
  config = lib.mkIf config.criomosHome.flowAgentStack.enable {
    xdg.configFile."user-tmpfiles.d/${data.personalClients}".text = ''
      d ${runtime}/flow 0700
      L ${runtime}/flow/bin - - - - ${clients}/bin
    '';
    systemd.user.services."herdr-${place}-server" = {
      Unit = {
        Description = "Herdr at ${place}, with the threads of its Flow Nexus";
        X-SwitchMethod = "keep-old";
        After = [ "niri.service" ];
      };
      Service = {
        Type = "exec";
        Environment = [ "HERDR_CONFIG_PATH=${herdrConfiguration}" ];
        ExecStart = "${pkgs.coreutils}/bin/env PATH=${runtime}/flow/bin:\${PATH} ${herdr}/bin/herdr --session ${place} server";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
