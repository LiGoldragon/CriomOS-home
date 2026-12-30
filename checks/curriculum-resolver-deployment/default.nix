{ pkgs, inputs, ... }:
# The curriculum command the Home installs answers from a Curriculum of its own
# revision. A Curriculum is a pair: its launcher starts the Nexus and the
# translator and gives them their place, and the place's deployment names the
# contexts. What Curriculum composes and refuses is its own tests' to hold.
let
  inherit (pkgs) lib;
  installed = pkgs.callPackage ../../packages/curriculum-resolver-deployment { inherit inputs; };
  inherit (installed) runtime;
  # The limits, files and sockets are those the declared place runs with.
  inherit ((lib.importJSON ../../modules/home/profiles/min/flow-agent-stack.json).curriculum)
    pair
    ordinaryClient
    ;
  limits = map toString [
    pair.frameDeadlineMilliseconds
    pair.frameCapacityBytes
    pair.retryDelayMilliseconds
    pair.textNodeLimit
    pair.textDepthLimit
  ];
  place = "check";
  startSeconds = 10;
  # Each context and the modules it declares: kind, subject and body.
  contexts = {
    psyche = [
      { kind = "Spirit"; subject = "core"; body = "SPIRIT_BODY"; }
      { kind = "Intent"; subject = "work"; body = "INTENT_BODY"; }
    ];
    mind = [ { kind = "Knowledge"; subject = "code"; body = "KNOWLEDGE_BODY"; } ];
    field = [ ];
  };
  file = module: "${lib.toLower module.kind}:${module.subject}:0.1.0.md";
  declaration = module: "{ { ${module.kind} ${module.subject} Number.{ 0 1 0 } } «${file module}» }";
  compose =
    subject:
    "ComposeStartup.{ { Check System } Claude [ { Spirit core Single.0 } { Intent work Single.0 } ] [ { Knowledge ${subject} Single.0 } ] [] }";
in
pkgs.runCommand "curriculum-resolver-contract"
  {
    nativeBuildInputs = [
      pkgs.git
      installed
    ];
  }
  ''
    # In memory: the Nexus syncs its Matrix to the disk before it opens its
    # sockets, and a build machine's busy disk can hold that for half a minute.
    work=$(mktemp -d -p /dev/shm)
    export HOME="$work/home" XDG_CONFIG_HOME="$work/config" XDG_RUNTIME_DIR="$work/run"
    runtime="$XDG_RUNTIME_DIR/nexus/${place}" state="$work/state" records="$work/records"
    mkdir -p "$HOME" "$XDG_CONFIG_HOME/nexus" "$records"
    mkdir -m 0700 -p "$runtime" "$state"
    printf '{ ${place} }\n' > "$XDG_CONFIG_HOME/nexus/${ordinaryClient.selector}"
    git config --global user.name check
    git config --global user.email check@example.invalid
    git config --global init.defaultBranch main

    commit() {
      git -C "$1" add --all
      git -C "$1" commit --quiet -m "$2"
    }
    ${lib.concatStrings (
      lib.mapAttrsToList (context: modules: ''
        git init --quiet "$work/${context}"
        ${lib.concatMapStrings (module: ''
          printf '%s\n' ${module.body} > "$work/${context}/${file module}"
        '') modules}
        printf '%s\n' ${
          lib.escapeShellArg "[ ${lib.concatMapStringsSep " " declaration modules} ]"
        } > "$work/${context}/modules.datom"
        commit "$work/${context}" "first context"
      '') contexts
    )}
    ${runtime}/bin/${pair.deploymentCompiler} > "$state/${pair.deploymentFile}" <<SETTINGS
    [
      PsycheRepository.«$work/psyche»
      MindContext.«$work/mind»
      FieldContext.«$work/field»
      RefreshProgram.«${pkgs.coreutils}/bin/true»
      RecordsDirectory.«$records»
    ]
    SETTINGS

    ${runtime}/bin/curriculum-pair "{ ${place} $runtime $state }" \
      ${runtime}/bin/curriculum-nexus ${runtime}/bin/curriculum-translator \
      ${lib.concatStringsSep " " limits} &
    pair=$!
    trap 'kill "$pair" 2>/dev/null || true; wait "$pair" || true; rm -r "$work"' EXIT
    timeout ${toString startSeconds} sh -c '
      until [ -S "$1/curriculum.sock" ] && [ -S "$1/${ordinaryClient.socket}" ]; do
        kill -0 "$2" || exit 1
        sleep 0.05
      done' wait "$runtime" "$pair"

    curriculum ${lib.escapeShellArg (compose "code")} | tee "$work/startup"
    grep -q '^StartupComposed\.' "$work/startup"
    for body in SPIRIT_BODY INTENT_BODY KNOWLEDGE_BODY; do grep -q "$body" "$work/startup"; done

    # The next answer is from the context as it then stands.
    printf 'NEXT_BODY\n' >> "$work/mind/${file (lib.head contexts.mind)}"
    commit "$work/mind" "next context"
    curriculum ${lib.escapeShellArg (compose "code")} > "$work/next"
    grep -q NEXT_BODY "$work/next"

    # A module it does not hold is refused, and a request it cannot read fails.
    curriculum ${lib.escapeShellArg (compose "absent")} | tee "$work/absent"
    grep -q '^Rejected\.' "$work/absent"
    if curriculum RebuildSkills; then exit 1; fi

    touch "$out"
  ''
