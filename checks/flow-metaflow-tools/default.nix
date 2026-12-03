# The initializer preserves explicit empty tool sets and gives a simplified
# judgment only its own prompt, rather than regular flow instructions.
{ pkgs, ... }:
pkgs.runCommand "flow-metaflow-tools"
  {
    nativeBuildInputs = [ pkgs.babashka pkgs.gnugrep ];
  }
  ''
    mkdir -p config/metaflow
    # The deployment generator emits the authored static corpus.  Input files
    # select the invocation context, but do not alter Configure.Metaflows.
    echo '{:modules {:system [:default-system] :user [:default-user]}}' > config/first.edn
    echo '{:modules {:system [:other-system] :user [:other-user]}}' > config/second.edn
    bb ${../../packages/flow-deployment/metaflows.clj} config/first.edn > first
    bb ${../../packages/flow-deployment/metaflows.clj} config/second.edn > second
    cmp first second
    grep -F 'Configure.Metaflows.[' first
    grep -F '{ { Psyche core Primary } [ spirit:core spirit:psyche spirit:ghost intent:context intent:design intent:main-flow intent:models intent:psyche intent:living-interaction intent:energy intent:belief-modules intent:fable ]' first
    grep -F '{ { Psyche test Quaternary } [ spirit:core spirit:ghost spirit:psyche intent:models vision:ethos vision:datom intent:energy ]' first
    grep -F 'FLOW_CORE_PRESENTATION_PROMPT=/home/li/primary/flows/9ef2c5/prompts/presentation-maker.md' ${../../modules/home/profiles/min/flow.nix}
    touch "$out"
  ''
