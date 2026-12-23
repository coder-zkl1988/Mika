// Mac-only. Decode in memory and return normalized rectangles for the test screen only.
import Foundation
import Vision

let png = FileHandle.standardInput.readDataToEndOfFile()
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
request.recognitionLanguages = ["en-US", "zh-Hans"]
try VNImageRequestHandler(data: png).perform([request])
var marks = [[String: Any]]()
let allowed = #"^(MIKA[0-9]{6}|TAP[0-9]+LIST[01](IDLE|EDIT|MATCH)|TAP[0-9]|LIST[01]|IDLE|EDIT|MATCH|TESTTAP|TESTINPUT|ROW[0-9]{3}|你好|MIKA)$"#
for row in request.results ?? [] {
    guard let candidate = row.topCandidates(1).first else { continue }
    let text = candidate.string.uppercased().filter { !$0.isWhitespace }
    let box = row.boundingBox
    let code = CommandLine.arguments.count == 2 && text == CommandLine.arguments[1] && 1 - box.midY < 0.16
    guard code || text.range(of: allowed, options: .regularExpression) != nil else { continue }
    marks.append(["value":text,"x":box.midX,"y":1-box.midY,"w":box.width,"h":box.height])
}
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: marks))
