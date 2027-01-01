# Render the pinned release for this part of the selected Home.
{ config, inputs, lib, pkgs, ... }:
let
  declaration = builtins.fromJSON (builtins.readFile ./flow-parallel.json);
  site = declaration.settings;
  cfg = config.criomosHome.parallelFlow;
  root = "${config.xdg.stateHome}/${cfg.name}";
  path = suffix: "${root}/${suffix}";
  flow = inputs.flow-parallel.outPath;
  curriculum = inputs.curriculum-parallel.outPath;
  curriculumBin = "${cfg.curriculumPackage}/bin";
  claudeLaunch = declaration.claudeLaunch;
  # Give Claude the same default home layout as stock, only in its launch.
  renderPrograms = lib.replaceStrings
    ([
      "PLACE/herdr/sessions/t/herdr.sock"
      "Environment.{ CLAUDE_CONFIG_DIR PLACE/claude }"
      "PLACE/claude/projects"
      "Arguments.[ --dangerously-skip-permissions ]"
      "PLACE"
      "RUNS/../opencode"
      " Environment.{ ANTHROPIC_BASE_URL http://127.0.0.1:PORT } Environment.{ ANTHROPIC_API_KEY played }"
    ] ++ claudeLaunch.omitEffects)
    ([
      (path "herdr/herdr/sessions/${cfg.name}/herdr.sock")
      "Environment.{ HOME ${config.home.homeDirectory} }"
      "${config.home.homeDirectory}/.claude/projects"
      "Arguments.[ --dangerously-skip-permissions ${lib.concatStringsSep " " claudeLaunch.extraArguments} ]"
      root
      "${flow}/opencode"
      ""
    ] ++ map (_: "") claudeLaunch.omitEffects);
  programs = renderPrograms (builtins.readFile "${flow}/runs/programs.datom");
  # This is the release's whole Flow tool description, also used by the gateway.
  toolText = lib.removeSuffix "»" (lib.last (lib.splitString "{ flow-mcp\n    flow\n    «"
    (lib.head (lib.splitString "\n    «One request, as its datom.» }" programs))));
  gateway = builtins.readFile "${flow}/runs/hermes.yaml";
  gatewayConfig = lib.replaceStrings
    [ "PLACE/place/translator" "PLACE" "TOOL" ]
    [ (path "flow/translator") root (builtins.toJSON toolText) ]
    ("plugins:\n" + lib.last (lib.splitString "\nplugins:\n" gateway));
  # Settings are for an empty place. Model selections and provider credentials
  # come with the authorized first seat, not with this side-by-side start.
  settings = ''
    {
      { ${path "curriculum/curriculum.sock"} ${toString site.curriculumTimeout} }
      { Outside Flow }
      [ Spirit Intent ]
      ${toString site.previousFlowsKept}
      []
      ${toString site.aheadTokens}
      None
      ${toString site.beginningMilliseconds}
      ${toString site.pauseMilliseconds}
    }
  '';
in
{
  config.criomosHome.parallelFlow = lib.mkIf cfg.enable {
    inherit programs settings;
    curriculumArguments = [
      "{ ${cfg.name} ${path "curriculum"} ${path "curriculum"} }"
      "${curriculumBin}/curriculum-nexus"
      "${curriculumBin}/curriculum-translator"
    ] ++ map toString site.curriculumLimits;
    curriculumDeployment = ''
      [
        RecordsDirectory.${path "curriculum"}
        PsycheRepository.${cfg.contextSources.psyche}
        MindContext.${cfg.contextSources.mind}
        FieldContext.${cfg.contextSources.field}
        RefreshProgram.${pkgs.coreutils}/bin/true
        RolesFile.None
        ${builtins.readFile "${curriculum}/reference/front-matter.datom"}
        ${builtins.readFile "${curriculum}/reference/kinds.datom"}
      ]
    '';
    hermes.configuration = gatewayConfig;
  };
}
