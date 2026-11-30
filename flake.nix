{
  description = "zig flake";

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
          system,
          inputs',
          ...
        }:

        let
          lib = pkgs.lib;
          fs = lib.fileset;
          zig = pkgs.zig_0_17;
          zigPkgs = inputs'.zig-flake.packages.zig_0_17_1;
          zls = zigPkgs.zls;
          runtimeLibs = [ ];
        in
        {
          devShells.default = pkgs.mkShell {
            buildInputs = runtimeLibs;
            nativeBuildInputs = [
              zig
              zls
              pkgs.pkg-config
            ];

            LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (runtimeLibs);
          };

          packages.default = zigPkgs.makePackage {
            pname = "ziginit";
            version = "0.1.0";
            meta.mainProgram = "ziginit";
            src = fs.toSource {
              root = ./.;
              fileset = fs.unions [
                ./src
                ./build.zig
                ./build.zig.zon
              ];
            };

            zigCompiler = zig;
            zigReleaseMode = "safe";
            zigFlags = [ ];

            depsHash = "sha256-pQpattmS9VmO3ZIQUFn66az8GSmB4IvYhTTCFn6SUmo=";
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
