# The flow MCP beside each thread of one Flow place (vision:flow-mcp:0):
# flow-mcp on the place's ordinary socket and flow-meta-mcp on its meta
# socket, each greeting the paired FromFlowId entrance the place's Flow
# serves (Flow 0.61.0 and later). The servers are flow-mcp's, from the
# input `input`; this module only names their sockets and declares them in
# Claude's MCP configuration.
#
# Claude: the place's Herdr session runs, first on its panes' PATH, a
# `claude` that adds --mcp-config with this place's two servers, after
# every argument Flow gives it. Flow starts each Claude with
# --strict-mcp-config when its metaflow leaves out ConfiguredMcpServers,
# which keeps out every other MCP configuration but not this one. The
# servers inherit the thread's FLOW_ID, which Flow exports to the pane.
# A Claude of any other place, or outside Flow, is not given them.
#
# Codex is given none. The only app-server is the shared one every live
# Codex thread runs in, and a place whose Flow serves no Codex thread would
# give each of them two tools that always fail; the servers join a Codex
# configuration once the place serves a Codex thread (direction 02p7).
#
# The runtime directory is /run/user/<uid>/nexus/<place>, as the place file
# names it (flow-nexus-place.nix); the uid is read when a server starts.
{
  place,
  input,
  claude,
}:
{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  package = inputs.${input}.packages.${system}.flow-mcp;

  # One server on one of the place's sockets.
  server =
    {
      binary,
      socket,
    }:
    pkgs.writeShellApplication {
      name = "${binary}-${place}";
      text = ''
        runtime="/run/user/$(id -u)/nexus/${place}"
        exec ${package}/bin/${binary} "$runtime/${socket}"
      '';
    };
  claudeServers = {
    flow = server {
      binary = "flow-mcp";
      socket = "flow.sock";
    };
    flow-meta = server {
      binary = "flow-meta-mcp";
      socket = "flow-meta.sock";
    };
  };
  command = drv: lib.getExe drv;

  claudeMcpConfig = pkgs.writeText "flow-mcp-claude-${place}.json" (
    builtins.toJSON {
      mcpServers = lib.mapAttrs (_: drv: {
        type = "stdio";
        command = command drv;
        args = [ ];
      }) claudeServers;
    }
  );
  # The place's claude: the session's own Claude, given the place's servers.
  claudeWithFlowMcp = pkgs.writeShellApplication {
    name = "claude";
    text = ''
      exec ${claude}/bin/claude "$@" --mcp-config ${claudeMcpConfig}
    '';
  };
in
{
  options.criomosHome.flowMcp.${place} = {
    claudePath = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = "${claudeWithFlowMcp}/bin";
      description = "The directory holding the place's claude, which adds its flow MCP servers; first on the place's Herdr panes' PATH.";
    };
    claudeMcpConfig = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = claudeMcpConfig;
      description = "The --mcp-config file naming the place's two servers for Claude.";
    };
  };
}
