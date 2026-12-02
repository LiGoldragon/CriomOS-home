# The flow MCP beside each thread of one Flow place (vision:flow-mcp:0):
# flow-mcp on the place's ordinary socket and flow-meta-mcp on its meta
# socket, each greeting the paired FromFlowId entrance the place's Flow
# serves (Flow 0.61.0 and later). The servers are flow-mcp's, from the
# input `input`; this module only names their sockets and declares them in
# each harness's MCP configuration.
#
# Claude: the place's Herdr session runs, first on its panes' PATH, a
# `claude` that adds --mcp-config with this place's two servers, after
# every argument Flow gives it. Flow starts each Claude with
# --strict-mcp-config when its metaflow leaves out ConfiguredMcpServers,
# which keeps out every other MCP configuration but not this one. The
# servers inherit the thread's FLOW_ID, which Flow exports to the pane.
# A Claude of any other place, or outside Flow, is not given them.
#
# Codex: the shared app-server's home (codexNextCandidate) declares the two
# servers in its config.toml, each with FLOW_MCP_CODEX_BINDINGS naming the
# place's binding view, flow-mcp-codex-bindings.json in its runtime
# directory. A Codex call names its thread; a thread the view does not bind
# exactly once is refused before any socket is opened.
#
# The runtime directory is /run/user/<uid>/nexus/<place>, as the place file
# names it (flow-nexus-place.nix); the uid is read when a server starts.
{
  place,
  input,
  claude,
}:
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  system = pkgs.stdenv.hostPlatform.system;
  package = inputs.${input}.packages.${system}.flow-mcp;

  # One server on one of the place's sockets; `codex` sets the binding view.
  server =
    {
      binary,
      socket,
      codex,
    }:
    pkgs.writeShellApplication {
      name = "${binary}-${lib.optionalString codex "codex-"}${place}";
      text = ''
        runtime="/run/user/$(id -u)/nexus/${place}"
        ${lib.optionalString codex ''export FLOW_MCP_CODEX_BINDINGS="$runtime/flow-mcp-codex-bindings.json"''}
        exec ${package}/bin/${binary} "$runtime/${socket}"
      '';
    };
  servers = codex: {
    flow = server {
      binary = "flow-mcp";
      socket = "flow.sock";
      inherit codex;
    };
    flow-meta = server {
      binary = "flow-meta-mcp";
      socket = "flow-meta.sock";
      inherit codex;
    };
  };
  claudeServers = servers false;
  codexServers = servers true;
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

  config.home.activation.${"flowMcpCodex-${place}"} = inputs.hexis.lib.mkManagedConfig {
    inherit lib pkgs;
    hexis = inputs.hexis.packages.${system}.default;
    file = "${config.criomosHome.codexNextCandidate.homeDirectory}/config.toml";
    declared.mcp_servers = lib.mapAttrs (_: drv: {
      command = command drv;
      args = [ ];
    }) codexServers;
    modes = lib.mapAttrs' (name: _: lib.nameValuePair "/mcp_servers/${name}" "always") codexServers;
  };
}
