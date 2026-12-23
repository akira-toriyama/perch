// swift-tools-version:6.0
//
// perch — keyboard-driven UI navigator for macOS.
//
// Architecture is hexagonal (Ports & Adapters), mirroring stroke /
// facet. See docs/architecture.md for the diagram.
//
//   PerchCore             pure logic: label-alphabet assignment,
//                         TOML config, models. No AppKit, no AX,
//                         no global hotkeys. Fully testable.
//
//   PerchAdapterMacOS     real-world glue: AX tree enumeration via
//                         AXUIElementCopyAttributeValue, global hotkey
//                         (Carbon RegisterEventHotKey), overlay panel,
//                         and AXPress dispatch. The only module that
//                         imports ApplicationServices or Carbon.
//
//   PerchAdapterTest      synthetic UIElementSource for end-to-end
//                         tests of label assignment + dispatch flow
//                         without a real frontmost app.
//
//   PerchApp              executable target: @main, CLI argv,
//                         Controller orchestration.
//
// Tests live under Tests/<Module>Tests. The app is config.toml-driven
// (no settings GUI) — the file is the only thing the user looks at.

import PackageDescription

let package = Package(
    name: "perch",
    // macOS-26 floor (family t-tbar lazy-bump, applied on the first sill-pin
    // bump past v2.0.0). String form — CLT's PackageDescription has no `.v26`
    // case and raising tools-version breaks its manifest parse.
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "perch", targets: ["PerchApp"]),
        .library(name: "PerchCore", targets: ["PerchCore"]),
    ],
    dependencies: [
        // sill, the family's shared library. PerchCore takes only its modules
        // without AppKit: `Palette` (themes), `ConfigSchema` (config.toml: one
        // `Spec` decodes it, checks it and emits its JSON Schema), `LogKit`,
        // `Glob`, `ScreenCoords`. The adapter adds `PaletteKit` and `Effects`,
        // the executable `CLIKit`, `FileWatch` and `DaemonKit`.
        // `.upToNextMinor` because a sill minor can still break, so no jump
        // happens by itself. sill also decides the version of swift-toml-edit,
        // whose types reach perch only through `ConfigSchema`.
        // To edit sill and perch together, swap this line for
        // `.package(path: "../sill")`.
        .package(url: "https://github.com/akira-toriyama/sill.git",
                 .upToNextMinor(from: "13.0.0")),
    ],
    targets: [
        .target(
            name: "PerchCore",
            dependencies: [
                .product(name: "Palette", package: "sill"),
                // ConfigSchema: `PerchConfig.file` reads, decodes and checks
                // config.toml by one `Spec`, which also emits its JSON Schema
                // (`perch config --emit-schema`).
                .product(name: "ConfigSchema", package: "sill"),
                // LogKit: the family's two-level logger. `Logging.swift`
                // declares the process-wide `log` (/tmp/perch.log, switched
                // by PERCH_DEBUG) here, so every layer reaches it without
                // crossing the layer rules.
                .product(name: "LogKit", package: "sill"),
                // Glob: the family's `*` / `?` match, for `[exclude].apps`.
                .product(name: "Glob", package: "sill"),
                // ScreenCoords: a rect between CG and AppKit coordinates, for
                // `OverlayArea`. It imports no AppKit.
                .product(name: "ScreenCoords", package: "sill"),
            ]),
        .target(
            name: "PerchAdapterMacOS",
            dependencies: [
                "PerchCore",
                .product(name: "Palette", package: "sill"),
                // Effects: sill's shared dynamic-theming atom. The overlay's
                // animated neon border resolves through Effects' `EffectSpec`
                // catalog + the pure `resolveBorder` (perch stays the
                // redraw-clock owner + NSColor materializer + glow compositor
                // — sill's app-side border contract), replacing perch's own
                // hand-rolled hue-rotation table. The pure half is
                // Sendable/no-AppKit; the @MainActor drawing half is consumed
                // ONLY here in the AppKit adapter, so PerchCore stays
                // AppKit-free.
                .product(name: "Effects", package: "sill"),
                // PaletteKit: sill's @MainActor theme RESOLVER (ROADMAP #5).
                // `HintPainter.resolvePalette` now hands the chosen `ThemeSpec`
                // to `PaletteKit.resolve`, which materialises every role
                // (foreground / error / the system-primary sentinel →
                // controlAccentColor) as an `NSColor`, replacing perch's
                // hand-rolled `color(hex:)` math. perch keeps ONLY the two
                // overlays sill doesn't model — the translucent pill surface
                // and the per-app accent override. Also supplies the shared
                // sRGB `NSColor(hex:)` used by the particle/search canvases.
                // AppKit-side, so consumed ONLY here in the adapter; PerchCore
                // stays pure (depends on `Palette` alone).
                .product(name: "PaletteKit", package: "sill"),
                // ScreenCoords: the frames that `OverlayCoords` reads from
                // `NSScreen`, in the CG coordinates of the AX elements.
                .product(name: "ScreenCoords", package: "sill"),
            ]),
        .target(name: "PerchAdapterTest", dependencies: ["PerchCore"]),
        .executableTarget(
            name: "PerchApp",
            dependencies: [
                "PerchCore",
                "PerchAdapterMacOS",
                // CLIKit: the family's one command-line grammar. perch
                // declares its domains, verbs and handlers once
                // (`PerchCLI.grammar`); CLIKit derives argv resolution,
                // help, `--version`, the usage errors and the exit.
                .product(name: "CLIKit", package: "sill"),
                // ConfigSchema: `config --validate` and `--doctor` report
                // what a `ConfigLoad` found.
                .product(name: "ConfigSchema", package: "sill"),
                // FileWatch: the family's config-file watcher. The daemon
                // hot-reloads ~/.config/perch/config.toml through it (it
                // follows the path through atomic saves and waits for a
                // missing file or directory).
                .product(name: "FileWatch", package: "sill"),
                // DaemonKit: the daemon's link to its CLI (`PerchApp.link`).
                // The daemon claims /tmp/perch.lock and observes commands;
                // a client verb checks the lock, posts, reads the status.
                .product(name: "DaemonKit", package: "sill"),
            ]),
        .testTarget(
            name: "PerchCoreTests",
            dependencies: [
                "PerchCore",
                .product(name: "Palette", package: "sill"),
                // LoggingTests reads the process logger's LogKit fields.
                .product(name: "LogKit", package: "sill"),
            ]),
        // The command line: every route of `PerchCLI.grammar` resolved
        // through CLIKit, the handlers that need no daemon dispatched, and
        // the doctor report built from fixed facts. `@testable import
        // PerchApp` works because the entry point is `@main enum PerchApp`,
        // not a main.swift.
        .testTarget(
            name: "PerchAppTests",
            dependencies: [
                "PerchApp",
                "PerchCore",
                .product(name: "CLIKit", package: "sill"),
                .product(name: "DaemonKit", package: "sill"),
            ]),
        // Drives the synthetic UIElementSource end-to-end through Core's
        // label assignment + match resolution — the real consumer of
        // PerchAdapterTest that the docs describe.
        .testTarget(
            name: "PerchIntegrationTests",
            dependencies: ["PerchCore", "PerchAdapterTest"]),
        // Tests of the pure-mapping bits of the macOS adapter
        // (e.g. `HotkeyMonitor.keyCode(for:)`) and of `ModeSession`
        // over a fake `KeyEventSource`. The system-bound
        // parts (AXSource walks, the event tap, overlay rendering)
        // can't be unit-tested without a live display + AX grant —
        // those stay verified manually via `./run.sh` + the
        // diagnostic log lines. Keep this target around as the
        // landing pad for any future adapter logic that's
        // testable in isolation.
        .testTarget(
            name: "PerchAdapterMacOSTests",
            dependencies: [
                "PerchAdapterMacOS",
                // BorderEffectMappingTests asserts perch's `BorderEffect`
                // case names still resolve in sill's shared `Effects`
                // catalog (`borderEffectFor`) after the 1.10 convergence.
                "PerchCore",
                .product(name: "Effects", package: "sill"),
                // PaletteResolveMappingTests pins the sill-PaletteKit colour
                // convergence (ROADMAP #5): `resolvePalette` reads sill's
                // resolved roles + sentinel and layers perch's accent override.
                .product(name: "PaletteKit", package: "sill"),
            ]),
    ]
)
