{
  description = "zig flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    zig-flake.url = "github:mikastiv/zig-flake";
    zig-flake.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      zig-flake,
    }:
    let
      lib = nixpkgs.lib;
      fs = lib.fileset;
      forAllSystemsUnpatched =
        f:
        builtins.mapAttrs (
          system: pkgs:
          f pkgs (
            zig-flake.packages.${system}.zig_0_17_1.override {
              patchEnv = false;
            }
          )
        ) nixpkgs.legacyPackages;
      forAllSystems =
        f:
        builtins.mapAttrs (
          system: pkgs: f system pkgs zig-flake.packages.${system}.zig_0_17_1
        ) nixpkgs.legacyPackages;
    in
    {
      devShells = forAllSystemsUnpatched (
        pkgs: zig: {
          default = pkgs.mkShellNoCC {
            buildInputs = [ ];
            nativeBuildInputs = [
              zig
              zig.zls
            ];
          };
        }
      );

      packages = forAllSystems (
        system: pkgs: zig: {
          default = pkgs.stdenvNoCC.mkDerivation {
            pname = "ziginit";
            version = "0.1.0";
            meta.mainProgram = "ziginit";
            src = fs.toSource {
              root = ./.;
              fileset = fs.intersection (fs.fromSource (lib.sources.cleanSource ./.)) (
                fs.unions [
                  ./src
                  ./build.zig
                  ./build.zig.zon
                ]
              );
            };

            buildInputs = [ ];
            nativeBuildInputs = [ zig ];
            dontInstall = true;
            strictDeps = true;

            configurePhase = ''
              export ZIG_GLOBAL_CACHE_DIR=$TEMP/.cache
            '';

            buildPhase = ''
              zig build install -Doptimize=ReleaseSafe --color off --prefix $out
            '';
          };
        }
      );
    };
}
