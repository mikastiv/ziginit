{
  description = "A Zig flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    zig-flake.url = "github:mikastiv/zig-flake";
    zig-flake.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      perSystem =
        {
          pkgs,
          inputs',
          ...
        }:

        let
          zig = inputs'.zig-flake.packages.zig_0_17_1;
          runtimeLibs = [ ];
        in
        {
          devShells.default = pkgs.mkShell {
            buildInputs = runtimeLibs;
            nativeBuildInputs = [
              zig
              pkgs.pkg-config
            ]
            ++ pkgs.lib.optional (zig ? zls) zig.zls;

            LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (runtimeLibs);
          };

          packages.default = zig.makePackage {
            pname = "ziginit";
            version = "0.1.0";
            src = pkgs.lib.fileset.toSource {
              root = ./.;
              fileset = pkgs.lib.fileset.unions [
                ./src
                ./build.zig
                ./build.zig.zon
              ];
            };

            zigReleaseMode = "safe";

            # depsHash = pkgs.lib.fakeHash;
            strictDeps = true;

            buildInputs = runtimeLibs;
            nativeBuildInputs = [
              pkgs.pkg-config
              pkgs.autoPatchelfHook
            ];
          };
        };
    };
}
