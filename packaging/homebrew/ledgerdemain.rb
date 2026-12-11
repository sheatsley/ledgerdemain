class Ledgerdemain < Formula
  desc "Sync items waiting on you in project ledgers to Reminders"
  homepage "https://github.com/sheatsley/ledgerdemain"
  url "https://github.com/sheatsley/ledgerdemain/archive/refs/tags/v@VERSION@.tar.gz"
  sha256 "@SHA256@"
  license "MIT"

  depends_on arch: :arm64
  depends_on macos: :ventura

  def install
    system "scripts/build.sh", "--disable-sandbox"
    bin.install ".build/release/ledgerdemain"
    pkgshare.install "config.example.toml"
  end

  def caveats
    <<~EOS
      ledgerdemain scans ~/repos/*/ledger.md. To change that, copy
      #{opt_pkgshare}/config.example.toml to ~/.config/ledgerdemain/config.toml.
      Check what it finds, then start syncing in the background:
        ledgerdemain status
        brew services start ledgerdemain
      The first sync asks for access to Reminders.
    EOS
  end

  service do
    run [opt_bin/"ledgerdemain", "watch"]
    keep_alive true
    log_path var/"log/ledgerdemain.log"
    error_log_path var/"log/ledgerdemain.log"
  end

  test do
    assert_equal "ledgerdemain #{version}", shell_output("#{bin}/ledgerdemain --version").strip
    (testpath/"repo/ledger.md").write <<~EOS
      ## Waiting on Ryan
      - [ ] O-1 Merge the release PR
    EOS
    (testpath/"config.toml").write <<~EOS
      roots = ["#{testpath}"]
    EOS
    assert_match "repo  1 open item", shell_output("#{bin}/ledgerdemain status --config #{testpath}/config.toml")
  end
end
