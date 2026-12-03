# v0609's tracked Curriculum: a second Curriculum Nexus of the v0609 place,
# beside curriculum-v0609 (the sealed one Flow is configured with, kept for
# rollback) and touching none of it. It is the verified tracked-cache design
# NEXT serves, declared: the Nexus and CLI of one Curriculum revision, built
# on that revision's own build base, its cohort refresh program
# (tracking/default.nix of the same revision, run by the Nexus as
# CURRICULUM_CONTEXT_REFRESH_PROGRAM before it reads its registry) and its
# roles. Nothing of NEXT's or the incumbent's is named: no store path, clone,
# state or socket.
#
# The refresh program reads one immutable JSON declaration
# (CURRICULUM_TRACKING_CONFIG). On a request at least cadenceSeconds after
# the last attempt, it asks each declared origin for its branch head and,
# for a head that moved, imports the cohort's checksum-pinned Git bundle
# into a disposable bare repository under the state directory, fetches from
# the origin itself negotiating from the last good revision, and requires
# the new head to descend from it. It exports the tree, writes .git/HEAD
# holding the revision, validates the staged cohort with the same Nexus and
# CLI on a scratch socket (every startup check composes, every closure check
# resolves as at the first cohort, no new declaration report), and only then
# publishes it: one rename of the read-only cohort under cohorts/<sha256 of
# its manifest>, with fresh bundles bound to it, and one replacement of the
# current link. A refused refresh serves the last good cohort. The Nexus
# reads current/psyche, current/mind and current/field.
#
# The first cohort is the bootstrap: the roles of the Curriculum revision
# and the three belief trees at the heads Home's lock holds, each with
# .git/HEAD holding its revision, and one Git bundle per belief holding its
# history to that head as refs/heads/observed. Each bundle is fetched for
# itself from its origin, by revision, and pinned by its SHA-256, which the
# JSON declaration repeats; the seed is built only after each bundle is
# shown to unpack whole and archive to exactly its bootstrap tree.
#
# Its directories: the configuration directory, where activation writes
# the declaration (the runtime root, /run/user/<uid>, is named at activation,
# since no declaration holds the uid), and the state directory, which holds
# the cohorts, their bundles (the cache) and, while a refresh runs, its
# disposable bare repositories (the clones). Both are owned directories,
# made parent-first by the ownedDirectories step before reloadSystemd; the
# runtime directory and its curriculum directory are the instance's own.
# A changed declaration needs a fresh state directory: the refresh program
# refuses a state bound to another declaration.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  place = config.criomosHome.flow0609.place;
  flow = config.criomosHome.flow0609;
  cfg = flow.trackedCurriculum;
  system = pkgs.stdenv.hostPlatform.system;
  surfaces = [
    "psyche"
    "mind"
    "field"
  ];
  absolute = lib.types.strMatching "/.+";
  runtimeRootMark = "@runtimeRoot@";
  # The Curriculum revision's own build base, as its flake builds it.
  context = cfg.source.inputs.base.lib.contexts.${system};

  # A module ID, kind:name:revision, as a Datom ModuleIdentity.
  moduleIdentity =
    id:
    let
      parts = lib.splitString ":" id;
    in
    if builtins.length parts != 3 then
      throw "criomosHome.flow0609.trackedCurriculum: ${id} is not kind:name:revision."
    else
      "{ ${lib.toUpper (lib.substring 0 1 (lib.elemAt parts 0))}${lib.substring 1 (-1) (lib.elemAt parts 0)} ${lib.elemAt parts 1} Single.${lib.elemAt parts 2} }";
  identities = ids: if ids == [ ] then "[]" else "[ ${lib.concatMapStringsSep " " moduleIdentity ids} ]";
  composeStartup =
    startup:
    "ComposeStartup.{ { ${startup.aspect} ${startup.topic} ${startup.model} } ${startup.harness} ${identities startup.system} ${identities startup.user} ${
      if startup.remembered == [ ] then "[]" else "[ ${lib.concatStringsSep " " startup.remembered} ]"
    } }";
  resolveSkills = startup: "ResolveSkills.${identities (startup.system ++ startup.user)}";

  # The bootstrap: the roles, and each belief tree with its revision.
  bootstrap = pkgs.runCommand "curriculum-tracked-${place}-bootstrap" { } (
    ''
      mkdir -p "$out"
      cp ${cfg.rolesFile} "$out/roles.datom"
    ''
    + lib.concatMapStrings (name: ''
      cp -R ${cfg.repositories.${name}.source} "$out/${name}"
      chmod -R u+w "$out/${name}"
      mkdir "$out/${name}/.git"
      printf '%s\n' ${cfg.repositories.${name}.source.rev} > "$out/${name}/.git/HEAD"
    '') surfaces
  );

  # One belief's history to its bootstrap head, as one Git bundle whose one
  # ref is refs/heads/observed, fetched for itself from the origin and
  # pinned by its SHA-256. Repacked without delta reuse on one thread, so the
  # bytes depend on the objects and the Git revision alone.
  seedBundle =
    name:
    let
      repository = cfg.repositories.${name};
      git = "${context.pkgs.git}/bin/git";
    in
    context.pkgs.stdenvNoCC.mkDerivation {
      name = "curriculum-tracked-${place}-${name}-${builtins.substring 0 7 repository.source.rev}.bundle";
      outputHashMode = "flat";
      outputHashAlgo = "sha256";
      outputHash = repository.bundleSha256;
      dontUnpack = true;
      buildPhase = ''
        export HOME="$TMPDIR" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
        export SSL_CERT_FILE="${context.pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        export GIT_SSL_CAINFO="$SSL_CERT_FILE"
        repository="$TMPDIR/repository.git"
        ${git} init --quiet --bare --template= "$repository"
        ${git} -C "$repository" fetch --quiet --no-tags --no-recurse-submodules -- ${lib.escapeShellArg repository.url} ${repository.source.rev}
        ${git} -C "$repository" update-ref refs/heads/observed ${repository.source.rev}
        rm -f "$repository/FETCH_HEAD"
        ${git} -C "$repository" -c pack.threads=1 repack -a -d -f -q --window=10 --depth=50
        ${git} -C "$repository" -c pack.threads=1 bundle create --quiet --version=2 "$out" refs/heads/observed
      '';
      dontInstall = true;
      dontFixup = true;
    };

  # The seed directory the declaration names: each bundle copied (the
  # program reads plain files only), after it unpacks whole, holds exactly
  # its one ref at the bootstrap revision, and archives to its bootstrap tree.
  seed = pkgs.runCommand "curriculum-tracked-${place}-git-seed" { nativeBuildInputs = [ context.pkgs.git ]; } (
    ''
      export HOME="$TMPDIR" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
      mkdir -p "$out"
    ''
    + lib.concatMapStrings (
      name:
      let
        bundle = seedBundle name;
        revision = cfg.repositories.${name}.source.rev;
      in
      ''
        repository="$TMPDIR/${name}.git"
        git init --quiet --bare --template= "$repository"
        heads=$(git -C "$repository" bundle list-heads ${bundle})
        [ "$heads" = "${revision} refs/heads/observed" ] || { echo "${name}: the bundle holds $heads" >&2; exit 1; }
        git -C "$repository" bundle verify --quiet ${bundle}
        git -C "$repository" bundle unbundle ${bundle} > /dev/null
        git -C "$repository" update-ref refs/heads/observed ${revision}
        git -C "$repository" fsck --full --strict --no-progress
        mkdir "$TMPDIR/${name}-tree"
        git -C "$repository" archive --format=tar ${revision} | tar -x -C "$TMPDIR/${name}-tree"
        diff -r --no-dereference --exclude=.git "$TMPDIR/${name}-tree" ${bootstrap}/${name}
        cp ${bundle} "$out/${name}.bundle"
      ''
    ) surfaces
  );

  declaration = {
    version = 2;
    runtime = "${runtimeRootMark}/${cfg.runtimeHome}";
    state = cfg.stateDirectory;
    records = cfg.recordsDirectory;
    bootstrap = "${bootstrap}";
    producer = "${cfg.package}/bin/curriculum-nexus";
    client = "${cfg.package}/bin/curriculum";
    git = cfg.git;
    noop = cfg.noop;
    repositories = lib.genAttrs surfaces (name: {
      inherit (cfg.repositories.${name}) url branch;
      bootstrap_revision = cfg.repositories.${name}.source.rev;
      bootstrap_bundle_sha256 = cfg.repositories.${name}.bundleSha256;
    });
    cadence_seconds = cfg.cadenceSeconds;
    command_timeout_seconds = cfg.commandTimeoutSeconds;
    refresh_deadline_seconds = cfg.refreshDeadlineSeconds;
    startup_checks = map composeStartup cfg.startupChecks;
    closure_checks = cfg.closureChecks;
    seed_bundles = "${seed}";
  };
  # The part of the declaration a state is bound to: the bootstrap heads,
  # their seed digests and the protected checks. A change to any of them
  # needs a fresh state (the refresh program refuses a state bound to
  # another declaration), so the default state directory is named by it.
  binding = builtins.substring 0 12 (
    builtins.hashString "sha256" (
      builtins.toJSON {
        inherit (declaration) repositories startup_checks closure_checks;
      }
    )
  );
  declarationTemplate = pkgs.writeText "curriculum-tracked-${place}.json.in" (builtins.toJSON declaration);

  startup = lib.types.submodule {
    options = {
      aspect = lib.mkOption { type = lib.types.enum [ "Psyche" "Mind" "Field" ]; };
      topic = lib.mkOption { type = lib.types.strMatching "[a-z][A-Za-z0-9-]*"; };
      model = lib.mkOption { type = lib.types.strMatching "[A-Z][a-z]+"; };
      harness = lib.mkOption { type = lib.types.enum [ "Claude" "Codex" ]; };
      system = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "The SYSTEM module IDs, kind:name:revision.";
      };
      user = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "The USER module IDs, kind:name:revision.";
      };
      remembered = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "The remembered flows, as Datom.";
      };
    };
  };
  repository =
    name: url: source: bundleSha256:
    lib.mkOption {
      type = lib.types.submodule {
        options = {
          url = lib.mkOption {
            type = lib.types.strMatching "https://[A-Za-z0-9.-]+/[A-Za-z0-9._/-]+";
            description = "The origin the refresh program reads and fetches from.";
          };
          branch = lib.mkOption {
            type = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9._/-]*";
            description = "The branch it tracks.";
          };
          source = lib.mkOption {
            type = lib.types.attrs;
            description = "The locked source of the bootstrap head; its rev is the bootstrap revision.";
          };
          bundleSha256 = lib.mkOption {
            type = lib.types.strMatching "[0-9a-f]{64}";
            description = "The SHA-256 of the seed bundle of the bootstrap head.";
          };
        };
      };
      default = {
        inherit url source bundleSha256;
        branch = "main";
      };
      description = "The ${name} belief: origin, branch, bootstrap head and seed digest.";
    };
in
{
  options.criomosHome.flow0609.trackedCurriculum = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Declare v0609's tracked Curriculum.";
    };
    name = lib.mkOption {
      type = lib.types.strMatching "[A-Za-z0-9-]+";
      default = "${place}-tracked";
      description = "Its Curriculum instance's name; the unit is curriculum-<name>.";
    };
    source = lib.mkOption {
      type = lib.types.attrs;
      default = inputs.curriculum-tracked-0609;
      description = "The Curriculum revision whose Nexus, CLI, refresh program and roles it runs.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default =
        (import "${cfg.source}/Cargo.nix" {
          inherit (context) pkgs buildRustCrateForPkgs;
          defaultCrateOverrides = context.crateOverrides;
          rootFeatures = [
            "default"
            "datom"
          ];
        }).rootCrate.build;
      description = "Its Nexus (bin/curriculum-nexus) and CLI (bin/curriculum), one package.";
    };
    refreshProgram = lib.mkOption {
      type = lib.types.package;
      default = context.pkgs.callPackage "${cfg.source}/tracking/default.nix" { };
      description = "The cohort refresh program (bin/curriculum-cohort-refresh).";
    };
    rolesFile = lib.mkOption {
      type = absolute;
      default = "${cfg.source}/roles.datom";
      description = "The roles, copied into the bootstrap.";
    };
    git = lib.mkOption {
      type = absolute;
      default = "${context.pkgs.git}/bin/git";
      description = "The Git the refresh program runs.";
    };
    noop = lib.mkOption {
      type = absolute;
      default = "${context.pkgs.coreutils}/bin/true";
      description = "The refresh program of the scratch Nexus that validates a cohort.";
    };
    runtimeHome = lib.mkOption {
      type = lib.types.strMatching "[^/].*";
      default = "nexus/${place}/curriculum-tracked-runtime";
      description = "Its XDG_RUNTIME_DIR, under the user's runtime directory.";
    };
    stateDirectory = lib.mkOption {
      type = absolute;
      default = "${config.xdg.stateHome}/nexus/${place}/curriculum-tracked-${binding}";
      description = "Its state: cohorts, bundles, binding, clock, owner and disposable clones. Named by the declaration's bootstrap heads, seed digests and protected checks, so a changed declaration starts from a fresh state.";
    };
    configDirectory = lib.mkOption {
      type = absolute;
      default = "${config.xdg.configHome}/nexus-${place}-curriculum-tracked";
      description = "Where activation writes its declaration; read by its refresh program alone.";
    };
    file = lib.mkOption {
      type = absolute;
      readOnly = true;
      default = "${cfg.configDirectory}/tracking.json";
      description = "Its declaration, CURRICULUM_TRACKING_CONFIG.";
    };
    recordsDirectory = lib.mkOption {
      type = absolute;
      default = "${config.home.homeDirectory}/primary/flows";
      description = "CURRICULUM_RECORDS_DIR.";
    };
    repositories = {
      psyche =
        repository "psyche" "https://github.com/LiGoldragon/psyche-belief.git" inputs.curriculum-tracked-0609-psyche
          "c5006dc5873c65980c9bf2a7a02f6290b6575de11d1a4f80b3c1afef480a5943";
      mind =
        repository "mind" "https://github.com/LiGoldragon/mind-belief.git" inputs.curriculum-tracked-0609-mind
          "9c13d2a74478e6c6895ced2415a17fe3dd6984a16e7cff74899252acce84774d";
      field =
        repository "field" "https://github.com/LiGoldragon/field-belief.git" inputs.curriculum-tracked-0609-field
          "7f4fe4e3b129dcd8a8cdc4eaf36c49e43012a12d785ed2e6636a11aa31ad4391";
    };
    cadenceSeconds = lib.mkOption {
      type = lib.types.ints.between 1 86400;
      default = 300;
      description = "The least time between two refresh attempts.";
    };
    commandTimeoutSeconds = lib.mkOption {
      type = lib.types.ints.between 1 22;
      default = 8;
      description = "The budget of each command of a refresh.";
    };
    refreshDeadlineSeconds = lib.mkOption {
      type = lib.types.ints.between 1 22;
      default = 18;
      description = "The budget of a whole refresh, below Flow's 30-second wait.";
    };
    destinations = lib.mkOption {
      type = lib.types.attrsOf startup;
      default = {
        direction = {
          aspect = "Psyche";
          topic = "direction";
          model = "Opus";
          harness = "Claude";
          system = [
            "intent:psyche:0"
            "intent:work:0"
            "spirit:knowing:0"
            "intent:design-faculty:0"
            "intent:living:0"
            "intent:relaying-the-living:0"
            "intent:direction:0"
            "intent:cosmology:0"
            "intent:configuration:0"
            "intent:whole:0"
          ];
          user = [
            "knowledge:flow-messaging:0"
            "knowledge:flow-control:0"
            "knowledge:offload:0"
            "vision:model-roles:0"
            "vision:energy-management:0"
            "vision:weaving:0"
          ];
        };
        weaving = {
          aspect = "Field";
          topic = "weaving";
          model = "Opus";
          harness = "Claude";
          system = [
            "spirit:knowing:0"
            "intent:work:0"
            "intent:living:0"
            "intent:relaying-the-living:0"
            "intent:configuration:0"
            "intent:cosmology:0"
            "vision:weaving:0"
          ];
          user = [
            "knowledge:flow-messaging:0"
            "knowledge:flow-control:0"
            "vision:thread-management:0"
            "knowledge:refresh-thresholds:0"
          ];
        };
        coordinator = {
          aspect = "Mind";
          topic = "coordinator";
          model = "Sol";
          harness = "Codex";
          system = [
            "intent:code-design:0"
            "intent:psyche:0"
            "intent:work:0"
            "spirit:knowing:0"
            "intent:design-faculty:0"
            "intent:living:0"
            "intent:relaying-the-living:0"
            "knowledge:offload:0"
            "intent:coding-fibers:0"
            "intent:coordination:0"
            "intent:cosmology:0"
            "intent:whole:0"
          ];
          user = [
            "vision:model-roles:0"
            "vision:energy-management:0"
            "vision:committing:0"
            "vision:code:0"
            "knowledge:flow-messaging:0"
            "knowledge:orchestrate:0"
          ];
        };
      };
      description = "v0609's destination records as Weaving gave them (flows/bbdefc/v0609-cohort-gate.md); every cohort must resolve each one's modules (closureChecks).";
    };
    startupChecks = lib.mkOption {
      type = lib.types.nonEmptyListOf startup;
      default = [
        cfg.destinations.direction
        {
          aspect = "Psyche";
          topic = "core";
          model = "Opus";
          harness = "Claude";
          system = [
            "spirit:knowing:0"
            "intent:work:0"
          ];
        }
      ];
      description = "The startups every cohort must compose: the destinations that compose as recorded, and the core startup. Weaving's and the coordinator's records place a vision or knowledge module in SYSTEM, which Curriculum refuses.";
    };
    closureChecks = lib.mkOption {
      type = lib.types.nonEmptyListOf (lib.types.strMatching "ResolveSkills\\..*");
      default = map resolveSkills (lib.attrValues cfg.destinations);
      description = "The closures every cohort must resolve exactly as the first did.";
    };
  };

  config = lib.mkIf (flow.enable && cfg.enable) {
    criomosHome.curriculumInstances.${cfg.name} = {
      inherit (cfg) package runtimeHome recordsDirectory;
      psychesRepository = "${cfg.stateDirectory}/current/psyche";
      mindContext = "${cfg.stateDirectory}/current/mind";
      fieldContext = "${cfg.stateDirectory}/current/field";
      refreshProgram = "${cfg.refreshProgram}/bin/curriculum-cohort-refresh";
      rolesFile = "${bootstrap}/roles.datom";
      trackingConfig = cfg.file;
    };

    # Its configuration and state directories, after their parents.
    criomosHome.ownedDirectories.absolute = [
      cfg.configDirectory
      cfg.stateDirectory
    ];

    # The declaration, written whole at every activation where it differs,
    # read-only, by a rename in its own directory, after that directory is
    # made and before any unit starts.
    home.activation.curriculumTrackedDeclaration0609 =
      lib.hm.dag.entryBetween [ "reloadSystemd" ] [ "writeBoundary" config.criomosHome.ownedDirectories.step ]
        ''
          runtimeRoot="/run/user/$(id -u)"
          declaration="$(mktemp)"
          ${pkgs.gnused}/bin/sed "s|${runtimeRootMark}|$runtimeRoot|g" ${declarationTemplate} > "$declaration"
          if [[ -L ${lib.escapeShellArg cfg.file} ]]; then
            errorEcho "curriculumTrackedDeclaration0609: ${cfg.file} is a symbolic link"
            rm -f "$declaration"
            exit 1
          elif ! ${pkgs.diffutils}/bin/cmp -s "$declaration" ${lib.escapeShellArg cfg.file}; then
            run ${pkgs.coreutils}/bin/install -m 0400 -T "$declaration" ${lib.escapeShellArg "${cfg.file}.next"}
            run ${pkgs.coreutils}/bin/mv -f -T ${lib.escapeShellArg "${cfg.file}.next"} ${lib.escapeShellArg cfg.file}
          fi
          rm -f "$declaration"
          unset declaration runtimeRoot
        '';
  };
}
