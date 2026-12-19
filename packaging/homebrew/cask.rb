cask "ledgerdemain" do
  version "__VERSION__"
  sha256 "__ZIP_SHA256__"

  url "https://github.com/sheatsley/ledgerdemain/releases/download/v#{version}/Ledgerdemain-#{version}.zip"
  name "Ledgerdemain"
  desc "Menu bar app that syncs GitHub and Gitea issues waiting on you to Reminders"
  homepage "https://github.com/sheatsley/ledgerdemain"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "Ledgerdemain.app"
  binary "#{appdir}/Ledgerdemain.app/Contents/MacOS/ledgerdemain"

  uninstall quit: "me.sheatsley.ledgerdemain"

  zap trash: [
    "~/.config/ledgerdemain",
    "~/.local/state/ledgerdemain",
    "~/Library/Logs/Ledgerdemain",
    "~/Library/Preferences/me.sheatsley.ledgerdemain.plist",
  ]

  caveats <<~EOS
    Ledgerdemain is not notarized, so macOS will block it the first time it opens.
    Allow it under System Settings → Privacy & Security → Open Anyway.

    To put reminders in a section per repo, Ledgerdemain opens its helper
    shortcut in Shortcuts the first time: choose Add Shortcut. The first time
    the shortcut runs, choose Always Allow so it may use Reminders. Both are
    asked once; without the shortcut, reminders go in the list without sections.
  EOS
end
