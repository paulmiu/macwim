class Macwim < Formula
  desc "Switch between apps and macOS Spaces with custom keyboard shortcuts"
  homepage "https://github.com/paulmiu/macwim"
  url "https://github.com/paulmiu/macwim.git",
      tag:      "v1.1.0",
      revision: "bccdaee9583af141a6ee670ecdd809ec7c2853d6"
  license "MIT"

  depends_on xcode: ["26.0", :build]
  depends_on macos: :tahoe

  def install
    ENV["DEVELOPER_DIR"] = MacOS::Xcode.prefix.to_s
    system "./script/package.sh", "local"
    system "/usr/bin/ditto", "-x", "-k", "build/local/macWim-#{version}-local.zip", prefix
  end

  def caveats
    <<~EOS
      Launch the app with this command.
        open "#{opt_prefix}/macWim.app"
      Use Grant Access in General to set up window control, then enable shortcuts.
      Rebuilding the locally signed app may require renewed permission.
    EOS
  end

  test do
    system "/bin/test", "-x", prefix/"macWim.app/Contents/MacOS/macWim"
    system "/usr/bin/codesign", "--verify", "--strict", prefix/"macWim.app"
  end
end
