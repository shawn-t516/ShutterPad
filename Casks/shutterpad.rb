cask "shutterpad" do
  version "0.2.4"
  sha256 "09c717af4a8bc7033d9c1eae9a5d9f7088fb9a31ff7e82f0b0775d4a1ab3a98c"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
