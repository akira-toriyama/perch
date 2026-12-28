# The source of this formula is packaging/homebrew/perch.rb in
# akira-toriyama/perch. Edit that file, not Formula/perch.rb in
# akira-toriyama/homebrew-tap. At every published release of perch, the
# update-tap workflow copies the file from the release tag over the tap's
# formula and fills in `url` and `sha256`, which hold placeholders in the
# source. The workflow refuses to overwrite an edit made in the tap unless the
# file at the release tag holds the same edit.
class Perch < Formula
  desc "Keyboard-driven UI navigator for macOS — label everything, type to click"
  homepage "https://github.com/akira-toriyama/perch"
  url "https://github.com/akira-toriyama/perch/archive/refs/tags/v0.0.0.tar.gz"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "MIT"
  head "https://github.com/akira-toriyama/perch.git", branch: "main"

  # swift-tools-version 6.0 requires a Swift 6 toolchain. Builds with
  # the Xcode CLT swift just as well as a full Xcode.app — no full
  # IDE required at install time. macOS 26 (Tahoe) is the floor:
  # perch's Package.swift declares `platforms: [.macOS("26.0")]`.
  depends_on macos: :tahoe

  def install
    # A plist that holds only the version, for the linker to put into the
    # binary. Started through the bin/perch symlink, perch does not find
    # Perch.app, and Bundle.main reads this plist.
    system "/usr/libexec/PlistBuddy", "-c",
           "Add :CFBundleShortVersionString string #{version}", buildpath/"version.plist"

    # SwiftPM resolves sill + swift-toml-edit (and their transitive
    # packages) from GitHub; --disable-sandbox lets swiftpm fetch and
    # write its cache under brew's restricted home.
    system "swift", "build", "--disable-sandbox", "-c", "release",
           "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
           "-Xlinker", "__info_plist", "-Xlinker", buildpath/"version.plist"

    app = prefix/"Perch.app"
    (app/"Contents/MacOS").mkpath
    (app/"Contents/Resources").mkpath
    cp "Info.plist", app/"Contents/Info.plist"
    cp ".build/release/perch", app/"Contents/MacOS/perch"

    # Info.plist's CFBundleIconFile = Perch.
    cp "assets/Perch.icns", app/"Contents/Resources/Perch.icns" if File.exist?("assets/Perch.icns")

    # Stamp the release version, as package.sh does from the git tag: a
    # tarball has no tag, and the committed Info.plist value is only a
    # fallback.
    system "/usr/libexec/PlistBuddy", "-c",
           "Set :CFBundleShortVersionString #{version}", app/"Contents/Info.plist"

    # Ship the signing script under share/: the user runs it once in a
    # terminal to create the persistent identity (the caveats).
    pkgshare.install "setup-signing-cert.sh", "app.vars" # the script reads app.vars beside it
    chmod 0755, pkgshare/"setup-signing-cert.sh"

    # Ad-hoc sign the bundle. An install cannot use the persistent
    # "perch Local Signing" identity: brew's build sandbox denies the
    # user's login keychain, and HOME is a temporary directory without
    # one. Measured with Homebrew 7.0.22 on macOS 26.5 (2026-12-22):
    # setup-signing-cert.sh exits 1 in an install, also with HOME set to the
    # user's home, and also when the user has already created the identity.
    system "codesign", "--force", "--sign", "-", app

    # Same binary doubles as the thin CLI client (`perch daemon
    # --reload`, `perch config --validate`, …).
    bin.install_symlink app/"Contents/MacOS/perch" => "perch"
  end

  def caveats
    <<~EOS
      perch is a keyboard-driven UI navigator (LSUIElement, no Dock icon).
      Press the global hotkey (default shift+space), and every clickable
      element in the frontmost app gets a short letter label — type the
      label to click. It works in native apps and in web content: Chromium
      browsers, Electron apps and embedded web views.

      ── One-time signing setup (preserves Accessibility across upgrades) ──

      `brew install`/`brew upgrade perch` cannot reach your login
      keychain, so it produces an ad-hoc-signed Perch.app — macOS would
      otherwise re-prompt for Accessibility every upgrade. Run these
      ONCE on first install, in a terminal (the script asks for your
      login password once):

        #{opt_pkgshare}/setup-signing-cert.sh   # creates 'perch Local Signing'
        codesign --force --sign "perch Local Signing" #{opt_prefix}/Perch.app

      After every subsequent `brew upgrade perch`, run the codesign line
      again and restart perch:

        codesign --force --sign "perch Local Signing" #{opt_prefix}/Perch.app
        perch daemon --quit
        open #{opt_prefix}/Perch.app

      Verify the persistent identity took:

        codesign -dvv #{opt_prefix}/Perch.app
        # expect: Authority=perch Local Signing

      ── First-run setup ──

        1) Drop the config template:
             curl --create-dirs -o ~/.config/perch/config.toml \\
               https://raw.githubusercontent.com/akira-toriyama/perch/main/config.toml
        2) Launch the daemon once so macOS shows the AX prompt:
             open #{opt_prefix}/Perch.app
        3) Grant Accessibility to "perch" (System Settings → Privacy &
           Security → Accessibility), then relaunch with `perch`.

      CLI (no daemon needed for these):
        perch config --validate   check config.toml against the schema
        perch config --doctor     health check (AX / config / daemon / hotkey)
        perch --help              all domains and verbs

      Client commands (talk to the running daemon over DNC):
        perch daemon --reload     re-read config.toml live
        perch daemon --show       active hotkey + last activation
        perch daemon --quit       terminate the running daemon

      Auto-start on login (optional):
        Add #{opt_prefix}/Perch.app to System Settings → General → Login Items.
    EOS
  end

  test do
    # Started through the bin/perch symlink, perch prints the version in the
    # binary's own plist. Started inside Perch.app, it prints the version in
    # the bundle's Info.plist. Each command in this test exits before perch
    # starts the agent: no AX, no hotkey.
    assert_equal "perch #{version}\n", shell_output("#{bin}/perch --version")
    perch = prefix/"Perch.app/Contents/MacOS/perch"
    assert_equal "perch #{version}\n", shell_output("#{perch} --version")
    # `config --emit-schema` prints config.toml's JSON Schema.
    schema = shell_output("#{perch} config --emit-schema")
    assert_match "http://json-schema.org/draft-07/schema#", schema
    assert_match "\"title\" : \"perch config.toml\"", schema
    # perch finds ~ through CoreFoundation, which reads CFFIXED_USER_HOME
    # and ignores the HOME that brew sets to testpath: without the
    # override, perch validates the user's own ~/.config/perch/config.toml.
    # testpath holds no config file, so perch validates its defaults and
    # prints the summary on stdout.
    ENV["CFFIXED_USER_HOME"] = testpath.to_s
    assert_match "perch: loaded hotkey=shift+space",
                 shell_output("#{bin}/perch config --validate")
  end
end
