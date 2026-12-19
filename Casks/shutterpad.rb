cask "shutterpad" do
  version "0.2.6"
  sha256 "617295069c2407140b383d50d8f3378fbb559fa2acf1505374ccff43fce8a867"

  url "https://github.com/shawn-t516/ShutterPad/releases/download/v#{version}/ShutterPad.zip"
  name "ShutterPad"
  desc "Menu bar camera shutter simulator for Force Touch trackpads"
  homepage "https://github.com/shawn-t516/ShutterPad"

  depends_on macos: :ventura

  app "ShutterPad.app"
end
