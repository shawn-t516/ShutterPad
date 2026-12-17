cask "shutterpad" do
  version "0.2.5"
  sha256 "538619f3d6b00691140002afe61fa19010c4ff2437f1ad337bc7f504ce0a9fcb"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
