{
  inputs,
  lib,
  self,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      config,
      ...
    }:
    let
      packageSet = import ./. {
        inherit
          pkgs
          inputs
          self
          system
          ;
      };
      metadata = packageSet.metadata;
      packageDirs = lib.filterAttrs (
        name: type: type == "directory" && builtins.pathExists (./. + "/${name}/default.nix")
      ) (builtins.readDir ./.);
      exported = builtins.attrNames packageSet.packages;
      expected = lib.concatMap (
        name:
        let
          data = metadata.${name};
        in
        lib.optionals (builtins.elem system data.platforms) ([ name ] ++ (data.dataOutputs or [ ]))
      ) (builtins.attrNames metadata);
      sorted = lib.sort (a: b: a < b);
      platformMismatch = builtins.filter (
        name:
        let
          package = packageSet.packages.${name};
        in
        sorted (package.meta.platforms or [ ]) != sorted metadata.${name}.platforms
      ) (builtins.filter (name: builtins.hasAttr name metadata) exported);
      missingProvenance = builtins.filter (
        name: (config.packages.${name}.meta.sourceProvenance or [ ]) == [ ]
      ) (builtins.attrNames config.packages);
    in
    {
      packages = packageSet.packages;
      checks = packageSet.checks // {
        package-platforms =
          assert lib.assertMsg (
            builtins.attrNames metadata == builtins.attrNames packageDirs
          ) "pkgs/metadata.nix and pkgs/*/default.nix register different packages";
          assert lib.assertMsg (sorted expected == sorted exported) ''
            Packages exported on ${system} differ from pkgs/metadata.nix:
            expected [${lib.concatStringsSep " " (sorted expected)}],
            got [${lib.concatStringsSep " " (sorted exported)}]'';
          assert lib.assertMsg (
            platformMismatch == [ ]
          ) "meta.platforms differs from pkgs/metadata.nix for: ${lib.concatStringsSep " " platformMismatch}";
          pkgs.runCommand "package-platforms" { } "touch $out";
        package-provenance =
          assert lib.assertMsg (missingProvenance == [ ]) ''
            Packages must declare meta.sourceProvenance:
            [${lib.concatStringsSep " " missingProvenance}]'';
          pkgs.runCommand "package-provenance" { } "touch $out";
      };
    };

  flake.packageMetadata =
    (import ./. {
      pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
      inherit inputs self;
      system = "x86_64-linux";
    }).metadata;

  flake.overlays.default =
    final: _:
    let
      metadata = import ./metadata.nix;
      packageExpression =
        name:
        final.callPackage (./. + "/${name}") {
          inherit inputs self;
          system = final.stdenv.hostPlatform.system;
        };
      packageFor =
        name:
        (packageExpression name).packages.${name}
          or (throw "Package ${name} is not available on ${final.stdenv.hostPlatform.system}");
      dataOutputFor = name: output: (packageExpression name).packages.${output};
    in
    lib.mapAttrs' (name: _: lib.nameValuePair name (packageFor name)) metadata
    // lib.listToAttrs (
      lib.concatMap (
        name:
        map (output: lib.nameValuePair output (dataOutputFor name output)) (
          metadata.${name}.dataOutputs or [ ]
        )
      ) (builtins.attrNames metadata)
    );

  flake.lib =
    (import ./. {
      pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
      inherit inputs self;
      system = "x86_64-linux";
    }).lib;
}
