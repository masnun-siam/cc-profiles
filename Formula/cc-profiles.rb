class CcProfiles < Formula
  desc "Run multiple Claude Code accounts in parallel"
  homepage "https://github.com/masnun-siam/cc-profiles"
  url "https://github.com/masnun-siam/cc-profiles.git",
      tag: "v0.1.1",
      revision: "36d249f699d6800dcc35e996097c29b2232172b9"
  license "MIT"

  def install
    bin.install "bin/cc-profile"
  end

  test do
    assert_match "usage:", shell_output("#{bin}/cc-profile 2>&1", 2)
  end
end
