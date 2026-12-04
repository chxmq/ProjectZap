import AppKit

/// Opt-in eval fixtures from real use: `defaults write com.zap.app zap.eval.harvest -bool YES`.
/// A ground fixture is a step's screenshot plus where the target really was: the AX box of a
/// target the learner clicked, or the spot the learner clicked when Zap pointed wrong. A plan
/// fixture is a finished task with the labels its steps used. Saved on this Mac only; an eval run
/// that names this folder in ZAP_EVAL_FIXTURES sends its screenshots to the chosen provider.
enum EvalHarvest {
    static var isOn: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "zap.eval.harvest")
        #else
        false  // A release build never saves screenshots, whatever flag a user or old build left set.
        #endif
    }

    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ZapEval/fixtures", isDirectory: true)

    /// `axBox` and `axPoint` are AX-global points; the fixture stores them in the saved image's pixels.
    static func saveGround(capture: ScreenCapturer.Capture, label: String, instruction: String, description: String,
                           targetType: String, app: String, axBox: CGRect?, axPoint: CGPoint?, source: String) {
        let screen = capture.screen.frame
        // Saved at the size the vision call sends (2048 px wide), not a 5-10 MB Retina PNG; above its
        // 0.6 quality so the eval's own re-encode stays close to what the model saw.
        guard screen.width > 0, axBox != nil || axPoint != nil,
              let (base64, size) = ScreenCapturer.compressedJPEGBase64(capture.image, maxWidth: 2048, quality: 0.85),
              let jpeg = Data(base64Encoded: base64) else { return }

        var json = pixelGeometry(screen: screen, axTop: ScreenCoordinates.axFrame(of: capture.screen).minY,
                                 savedWidth: size.width, axBox: axBox, axPoint: axPoint)
        guard targetInImage(json, size: size) else {
            DebugLogger.log("EVAL", "skipped \(source) fixture: target is off the captured display")
            return
        }
        json.merge(["kind": "ground", "label": label, "instruction": instruction, "description": description,
                    "targetType": targetType, "app": app, "source": source,
                    "imageSize": [Int(size.width), Int(size.height)]]) { $1 }

        let id = "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4))"
        guard write(json, id: id) else { return }
        try? jpeg.write(to: folder.appendingPathComponent("\(id).jpg"))
        DebugLogger.log("EVAL", "harvested \(source) fixture \(id) for '\(label.isEmpty ? description : label)'")
    }

    /// `box`, `point` and `scale` (pixels per point) in an image `savedWidth` px across `screen`.
    static func pixelGeometry(screen: CGRect, axTop: CGFloat, savedWidth: CGFloat,
                              axBox: CGRect?, axPoint: CGPoint?) -> [String: Any] {
        let scale = savedWidth / screen.width
        func px(_ p: CGPoint) -> [Int] { [Int((p.x - screen.minX) * scale), Int((p.y - axTop) * scale)] }
        var json: [String: Any] = ["scale": Double(scale)]
        if let b = axBox { json["box"] = px(b.origin) + px(CGPoint(x: b.maxX, y: b.maxY)) }
        if let p = axPoint { json["point"] = px(p) }
        return json
    }

    /// The target's centre (the box's, else the point, as the eval scores it) lies in the saved image.
    /// A click on another display lands outside it, where no model can point.
    static func targetInImage(_ json: [String: Any], size: CGSize) -> Bool {
        let centre = (json["box"] as? [Int]).map { [Double($0[0] + $0[2]) / 2, Double($0[1] + $0[3]) / 2] }
            ?? (json["point"] as? [Int])?.map(Double.init)
        guard let c = centre else { return false }
        return CGRect(origin: .zero, size: size).contains(CGPoint(x: c[0], y: c[1]))
    }

    static func savePlan(task: String, app: String, screenContext: String, expect: [String]) {
        guard !expect.isEmpty else { return }
        if write(["kind": "plan", "task": task, "app": app, "screenContext": screenContext, "expect": expect],
                 id: "plan-\(Int(Date().timeIntervalSince1970))") {
            DebugLogger.log("EVAL", "harvested a plan fixture")
        }
    }

    private static func write(_ json: [String: Any], id: String) -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) else { return false }
        return (try? data.write(to: folder.appendingPathComponent("\(id).json"))) != nil
    }
}
