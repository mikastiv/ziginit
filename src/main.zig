const std = @import("std");

const default_zig_version: std.SemanticVersion = .{ .major = 0, .minor = 17, .patch = 1 };

const Fingerprint = packed struct(u64) {
    id: u32,
    checksum: u32,

    fn int(f: Fingerprint) u64 {
        return @bitCast(f);
    }
};

const usage =
    \\usage: ziginit <project name>
    \\
;

fn fatal(err: anyerror) noreturn {
    std.process.fatal("{t}", .{err});
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const io = init.io;

    const args = try init.minimal.args.toSlice(allocator);

    var pname: ?[]const u8 = null;

    for (args[1..]) |arg| {
        if (pname != null) {
            fatal(error.DuplicateArgument);
        }
        pname = arg;
    }

    const zig_version_str = try std.fmt.allocPrint(allocator, "{f}", .{default_zig_version});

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

    try writeFile(io, project_dir, "build.zig", build_zig, .{project_name.items});
    try writeFile(io, project_dir, "build.zig.zon", build_zig_zon, .{ project_name.items, fingerprint.int(), zig_version_str });
    try writeFile(io, project_dir, "src/main.zig", main_zig, .{});

    _ = try std.process.run(allocator, io, .{
        .argv = &.{ "nix", "flake", "init", "--refresh", "-t", "github:mikastiv/zig-flake#default" },
        .cwd = .{ .dir = project_dir },
    });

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
