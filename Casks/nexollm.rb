cask "nexollm" do
  version "0.9.6"
  sha256 "fca0b57bfd27f7f94e0d2dbaf495935848a9d77406f747cb77ec4a99d63a21c1"

  url "https://github.com/edevscomp/NexoLLM/releases/download/v#{version}/NexoLLM-macos.dmg"
  name "NexoLLM"
  desc "On-device inline autocomplete and writing tools for every app"
  homepage "https://github.com/edevscomp/NexoLLM"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "NexoLLM.app"

  zap trash: [
    "~/Library/Application Support/NexoLLM",
    "~/Library/Caches/com.edevs.NexoLLM",
    "~/Library/HTTPStorages/com.edevs.NexoLLM",
    "~/Library/LaunchAgents/com.edevs.NexoLLM.plist",
    "~/Library/Logs/NexoLLM*.log",
    "~/Library/Preferences/com.edevs.NexoLLM.plist",
  ]

  caveats <<~EOS
    NexoLLM is not notarized yet, so the first launch is blocked by Gatekeeper:
    open System Settings › Privacy & Security and click "Open Anyway" once.
    Then grant Accessibility access when NexoLLM asks for it.
  EOS
end
