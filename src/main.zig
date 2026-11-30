const std = @import("std");

const default_zig_version: std.SemanticVersion = .{ .major = 0, .minor = 17, .patch = 1 };
const nixpkgs_version = "nixos-unstable";
const zig_flake_repo = "github:mikastiv/zig-flake";

const Fingerprint = packed struct(u64) {
    id: u32,
    checksum: u32,

    fn int(f: Fingerprint) u64 {
        return @bitCast(f);
    }
};

const usage =
    \\usage: ziginit [options] <project name>
    \\
    \\options:
    \\  -h, --help                 print help text
    \\  --package                  initialize the flake as a package also
    \\  --no-cc                    use the NoCC nix environment
    \\  --zig-version=[version]    set the zig compiler version
    \\
;

fn fatal(err: anyerror) noreturn {
    std.process.fatal("{t}", .{err});
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const io = init.io;

    var stderr_buffer: [1024]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(io, &stderr_buffer);
    const stderr = &stderr_writer.interface;

    const args = (try init.minimal.args.toSlice(allocator))[1..];

    var pname: ?[]const u8 = null;
    var zig_version = default_zig_version;
    var is_flake_package = false;
    var no_cc = false;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "-")) {
            if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
                try stderr.writeAll(usage);
                try stderr.flush();
                return;
            } else if (std.mem.eql(u8, arg, "--package")) {
                is_flake_package = true;
            } else if (std.mem.eql(u8, arg, "--no-cc")) {
                no_cc = true;
            } else if (std.mem.cutPrefix(u8, arg, "--zig-version=")) |version| {
                zig_version = try .parse(version);
            } else {
                fatal(error.InvalidOption);
            }
        } else {
            if (pname != null) {
                fatal(error.DuplicateArgument);
            }
            pname = arg;
        }
    }

    const zig_version_major_minor_patch = try std.fmt.allocPrint(allocator, "zig_{d}_{d}_{d}", .{ zig_version.major, zig_version.minor, zig_version.patch });
    const zig_version_major_minor = try std.fmt.allocPrint(allocator, "zig_{d}_{d}", .{ zig_version.major, zig_version.minor });
    const zig_version_str = try std.fmt.allocPrint(allocator, "{f}", .{zig_version});

    var project_name: std.ArrayList(u8) = .empty;
    if (pname) |name|
        try project_name.appendSlice(allocator, name)
    else
        fatal(error.MissingArgument);

    std.mem.replaceScalar(u8, project_name.items, '-', '_');
    std.mem.replaceScalar(u8, project_name.items, ' ', '_');

    var i: usize = 0;
    while (i < project_name.items.len) {
        project_name.items[i] = std.ascii.toLower(project_name.items[i]);
        if (!std.ascii.isAlphanumeric(project_name.items[i]) and project_name.items[i] != '_') {
            _ = project_name.orderedRemove(i);
            continue;
        }

        i += 1;
    }

    if (std.ascii.isDigit(project_name.items[0])) {
        try project_name.insert(allocator, 0, '_');
    }

    try std.Io.Dir.cwd().createDir(io, pname.?, .default_dir);

    const rng_impl: std.Random.IoSource = .{ .io = io };
    const rng = rng_impl.interface();

    const fingerprint: Fingerprint = .{
        .id = rng.intRangeLessThan(u32, 1, 0xffffffff),
        .checksum = std.hash.Crc32.hash(project_name.items),
    };

    const project_dir = try std.Io.Dir.cwd().openDir(io, pname.?, .{});
    try project_dir.createDir(io, "src", .default_dir);

    const no_cc_str: []const u8 = if (no_cc) "NoCC" else "";

    try writeFile(io, project_dir, "build.zig", build_zig, .{project_name.items});
    try writeFile(io, project_dir, "build.zig.zon", build_zig_zon, .{ project_name.items, fingerprint.int(), zig_version_str });
    try writeFile(io, project_dir, "src/main.zig", main_zig, .{});
    if (is_flake_package) {
        try writeFile(io, project_dir, "flake.nix", flake_package, .{ nixpkgs_version, zig_flake_repo, zig_version_major_minor, zig_version_major_minor_patch, no_cc_str, project_name.items, project_name.items });
    } else {
        try writeFile(io, project_dir, "flake.nix", flake, .{ nixpkgs_version, zig_flake_repo, zig_version_major_minor, zig_version_major_minor_patch, no_cc_str });
    }
    try writeFile(io, project_dir, ".envrc", envrc, .{});
    try writeFile(io, project_dir, ".gitignore", gitignore, .{});

    _ = try std.process.run(allocator, io, .{
        .argv = &.{ "git", "init" },
        .cwd = .{ .dir = project_dir },
    });

    _ = try std.process.run(allocator, io, .{
        .argv = &.{ "git", "add", "." },
        .cwd = .{ .dir = project_dir },
    });
}

fn writeFile(io: std.Io, dir: std.Io.Dir, filename: []const u8, comptime content: []const u8, args: anytype) !void {
    const file = try dir.createFile(io, filename, .{ .truncate = false });
    defer file.close(io);

    var file_buffer: [1024]u8 = undefined;
    var file_writer = file.writer(io, &file_buffer);
    const writer = &file_writer.interface;

    try writer.print(content, args);
    try writer.flush();
}

const build_zig =
    \\const std = @import("std");
    \\
    \\pub fn build(b: *std.Build) void {{
    \\    const target = b.standardTargetOptions(.{{}});
    \\    const optimize = b.standardOptimizeOption(.{{}});
    \\
    \\    const exe = b.addExecutable(.{{
    \\        .name = "{s}",
    \\        .root_module = b.createModule(.{{
    \\            .root_source_file = b.path("src/main.zig"),
    \\            .target = target,
    \\            .optimize = optimize,
    \\        }}),
    \\    }});
    \\
    \\    b.installArtifact(exe);
    \\
    \\    const run_step = b.step("run", "Run the app");
    \\
    \\    const run_cmd = b.addRunArtifact(exe);
    \\    run_step.dependOn(&run_cmd.step);
    \\
    \\    run_cmd.step.dependOn(b.getInstallStep());
    \\    run_cmd.addPassthruArgs();
    \\}}
    \\
;

const build_zig_zon =
    \\.{{
    \\    .name = .{s},
    \\    .version = "0.1.0",
    \\    .fingerprint = 0x{x},
    \\    .minimum_zig_version = "{s}",
    \\    .dependencies = .{{}},
    \\    .paths = .{{
    \\        "build.zig",
    \\        "build.zig.zon",
    \\        "src",
    \\    }},
    \\}}
    \\
;

const main_zig =
    \\const std = @import("std");
    \\
    \\pub fn main() !void {{
    \\    std.debug.print("All your {{s}} are belong to us.\n", .{{"codebase"}});
    \\}}
    \\
;

const flake =
    \\{{
    \\  description = "zig flake";
    \\
    \\  inputs = {{
    \\    nixpkgs.url = "github:NixOS/nixpkgs/{s}";
    \\    flake-parts.url = "github:hercules-ci/flake-parts";
    \\    zig-flake.url = "{s}";
    \\    zig-flake.inputs.nixpkgs.follows = "nixpkgs";
    \\  }};
    \\
    \\  outputs =
    \\    inputs@{{
    \\      self,
    \\      flake-parts,
    \\      ...
    \\    }}:
    \\    flake-parts.lib.mkFlake {{ inherit inputs; }} {{
    \\      systems = [
    \\        "x86_64-linux"
    \\        "aarch64-linux"
    \\      ];
    \\
    \\      perSystem =
    \\        {{
    \\          pkgs,
    \\          system,
    \\          inputs',
    \\          ...
    \\        }}:
    \\
    \\        let
    \\          zig = pkgs.{s};
    \\          zigPkgs = inputs'.zig-flake.packages.{s};
    \\          zls = zigPkgs.zls;
    \\          runtimeLibs = [ ];
    \\        in
    \\        {{
    \\          devShells.default = pkgs.mkShell{s} {{
    \\            buildInputs = runtimeLibs;
    \\            nativeBuildInputs = [
    \\              zig
    \\              zls
    \\              pkgs.pkg-config
    \\            ];
    \\
    \\            LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (runtimeLibs);
    \\          }};
    \\        }};
    \\    }};
    \\}}
    \\
;

const flake_package =
    \\{{
    \\  description = "zig flake";
    \\
    \\  inputs = {{
    \\    nixpkgs.url = "github:NixOS/nixpkgs/{s}";
    \\    flake-parts.url = "github:hercules-ci/flake-parts";
    \\    zig-flake.url = "{s}";
    \\    zig-flake.inputs.nixpkgs.follows = "nixpkgs";
    \\  }};
    \\
    \\  outputs =
    \\    inputs@{{
    \\      self,
    \\      flake-parts,
    \\      ...
    \\    }}:
    \\    flake-parts.lib.mkFlake {{ inherit inputs; }} {{
    \\      systems = [
    \\        "x86_64-linux"
    \\        "aarch64-linux"
    \\      ];
    \\
    \\      perSystem =
    \\        {{
    \\          pkgs,
    \\          system,
    \\          inputs',
    \\          ...
    \\        }}:
    \\
    \\        let
    \\          lib = pkgs.lib;
    \\          fs = lib.fileset;
    \\          zig = pkgs.{s};
    \\          zigPkgs = inputs'.zig-flake.packages.{s};
    \\          zls = zigPkgs.zls;
    \\          runtimeLibs = [ ];
    \\        in
    \\        {{
    \\          devShells.default = pkgs.mkShell{s} {{
    \\            buildInputs = runtimeLibs;
    \\            nativeBuildInputs = [
    \\              zig
    \\              zls
    \\              pkgs.pkg-config
    \\            ];
    \\
    \\            LD_LIBRARY_PATH = pkgs.lib.makeLibraryPath (runtimeLibs);
    \\          }};
    \\
    \\          packages.default = zigPkgs.makePackage {{
    \\            pname = "{s}";
    \\            version = "0.1.0";
    \\            meta.mainProgram = "{s}";
    \\            src = fs.toSource {{
    \\              root = ./.;
    \\              fileset = fs.unions [
    \\                ./src
    \\                ./build.zig
    \\                ./build.zig.zon
    \\              ];
    \\            }};
    \\
    \\            zigCompiler = zig;
    \\
    \\            zigReleaseMode = "safe";
    \\            zigFlags = [ ];
    \\
    \\            depsHash = lib.fakeHash;
    \\            zigDeps = [ ]; # remove if using any dependencies
    \\
    \\            strictDeps = true;
    \\            buildInputs = runtimeLibs;
    \\            nativeBuildInputs = [
    \\              pkgs.pkg-config
    \\              pkgs.autoPatchelfHook
    \\            ];
    \\          }};
    \\        }};
    \\    }};
    \\}}
    \\
;

const envrc =
    \\use flake
    \\
;

const gitignore =
    \\.zig-cache
    \\zig-out
    \\zig-pkg
    \\
;
