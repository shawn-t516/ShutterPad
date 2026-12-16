cask "shutterpad" do
  version "0.2.3"
  sha256 "4a8777b385a1f84dcb6dea2dc83131fe55c1588c4d7704c7eaf73add7c808596"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
