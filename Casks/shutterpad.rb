cask "shutterpad" do
  version "0.2.2"
  sha256 "85a425223566dd3dc7641c354222c4bc28465b76e099698603a89e565d0ff241"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
