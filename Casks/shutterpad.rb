cask "shutterpad" do
  version "0.2.1"
  sha256 "ee6ab9ccf9a183ec8e7c3b971a871e2943e8694c842f6f9eda0fa5d64eea652d"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
