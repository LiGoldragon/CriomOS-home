{ pkgs, inputs, ... }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  lane = builtins.fromJSON (builtins.readFile ./lane.json);
  communication = inputs.communication-071-side.packages.${system}.default;
  ordinaryFlow = input: "${input.packages.${system}.default}/bin/flow";
  flowSocket = place: "${lane.targetRuntime}/${lane.runtimeRoot}/${place}/flow.sock";
  incumbent = {
    executable = ordinaryFlow inputs.flow-0810;
    socket = flowSocket lane.place;
  };
  receiver = {
    executable = ordinaryFlow inputs.flow-0984-side;
    socket = flowSocket lane.referenced.place;
    inherit (lane.referenced) faculty;
  };
  quote = atom: "«${atom}»";
  ingress = pkgs.writeText "communication-071-ingress.datom" ''
    { ${quote "${pkgs.coreutils}/bin/env"}
      ${lane.socketVariable}
      ${quote incumbent.socket}
      { { ${pkgs.lib.concatStringsSep " " receiver.faculty} }
        ${quote receiver.executable}
        ${quote receiver.socket} } }
  '';
  selector = pkgs.writeText "communication.datom" "{ ${lane.place} }\n";
  runtimeDirectory = "${lane.runtimeRoot}/${lane.name}";
  ingressFile = "%t/${runtimeDirectory}/ingress.datom";
  place = "{ ${quote lane.place} ${quote "%t/${lane.runtimeRoot}/${lane.place}"} ${quote "%h/${lane.stateRoot}/${lane.place}"} }";
  pair = "${communication}/bin/communication-pair";
  unit = pkgs.writeText "${lane.unit}.service" ''
    [Unit]
    Description=Communication Nexus 0.7.1, main owner

    [Service]
    Type=exec
    UMask=0077
    Restart=no
    RuntimeDirectory=${runtimeDirectory}
    RuntimeDirectoryMode=0700
    Environment=COMMUNICATION_INGRESS_ROUTES_FILE=${ingressFile}
    ExecStartPre=${pkgs.coreutils}/bin/install -m 0600 ${ingress} ${ingressFile}
    ExecStart=${pair} "${place}"
  '';
  readback = pkgs.writeText "communication-071-readback.json" (builtins.toJSON {
    inherit communication incumbent receiver pair;
    inherit (lane) targetRuntime place unit;
    runtime = "${lane.targetRuntime}/${lane.runtimeRoot}/${lane.place}";
    ingressData = toString ingress;
  });
in
pkgs.runCommand lane.name { } ''
  mkdir -p "$out/share/systemd/user" "$out/share/${lane.name}/client-config/nexus"
  ln -s ${communication}/bin "$out/bin"
  ln -s ${unit} "$out/share/systemd/user/${lane.unit}.service"
  ln -s ${ingress} "$out/share/${lane.name}/ingress.datom"
  ln -s ${readback} "$out/share/${lane.name}/readback.json"
  ln -s ${selector} "$out/share/${lane.name}/client-config/nexus/communication.datom"
''
