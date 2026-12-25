import Flutter
import UIKit

/// Forwards Apple Pencil hover, double-tap, squeeze, and barrel roll to Dart.
final class PencilBridge: NSObject, UIPencilInteractionDelegate, FlutterStreamHandler,
  UIGestureRecognizerDelegate
{
  static let shared = PencilBridge()

  private var eventSink: FlutterEventSink?
  private weak var attachedView: UIView?
  private var interaction: UIPencilInteraction?
  private var hoverRecognizer: UIHoverGestureRecognizer?
  private var canvasFeedback: AnyObject?
  private var attachTimer: Timer?

  func start(messenger: FlutterBinaryMessenger) {
    let events = FlutterEventChannel(name: "com.orbixa/pencil", binaryMessenger: messenger)
    events.setStreamHandler(self)
    let methods = FlutterMethodChannel(name: "com.orbixa/pencil-control", binaryMessenger: messenger)
    methods.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "haptic":
        let args = call.arguments as? [String: Any]
        let x = (args?["x"] as? NSNumber)?.doubleValue ?? 0
        let y = (args?["y"] as? NSNumber)?.doubleValue ?? 0
        self?.playHaptic(at: CGPoint(x: x, y: y))
        result(nil)
      case "preferredActions":
        result([
          "tap": Self.actionName(UIPencilInteraction.preferredTapAction),
          "squeeze": Self.squeezeActionName(),
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    attachTimer?.invalidate()
    attachTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
      self?.attachIfNeeded()
    }
    attachIfNeeded()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink = events
    attachIfNeeded()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func attachIfNeeded() {
    guard let view = Self.keyView() else { return }
    if attachedView === view, interaction?.view === view { return }
    if let old = interaction, let oldView = old.view {
      oldView.removeInteraction(old)
    }
    if let hoverRecognizer, let oldView = hoverRecognizer.view {
      oldView.removeGestureRecognizer(hoverRecognizer)
    }
    let interaction = UIPencilInteraction()
    interaction.delegate = self
    view.addInteraction(interaction)
    self.interaction = interaction

    let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
    hover.cancelsTouchesInView = false
    hover.delegate = self
    view.addGestureRecognizer(hover)
    hoverRecognizer = hover
    attachedView = view

    if #available(iOS 17.5, *) {
      let generator = UICanvasFeedbackGenerator(view: view)
      generator.prepare()
      canvasFeedback = generator
    }
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
  ) -> Bool {
    true
  }

  @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
    guard let view = recognizer.view else { return }
    let location = recognizer.location(in: view)
    var payload: [String: Any] = [
      "type": recognizer.state == .ended || recognizer.state == .cancelled ? "hoverEnd" : "hover",
      "x": location.x,
      "y": location.y,
      "z": 0,
      "azimuth": 0,
      "altitude": 0,
      "roll": 0,
    ]
    if #available(iOS 16.1, *) {
      payload["z"] = recognizer.zOffset
    }
    if #available(iOS 16.4, *) {
      payload["azimuth"] = recognizer.azimuthAngle(in: view)
      payload["altitude"] = recognizer.altitudeAngle
    }
    if #available(iOS 17.5, *) {
      payload["roll"] = recognizer.rollAngle
    }
    eventSink?(payload)
  }

  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    emitTap(pose: nil)
  }

  @available(iOS 17.5, *)
  func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap)
  {
    emitTap(pose: tap.hoverPose)
  }

  @available(iOS 17.5, *)
  func pencilInteraction(
    _ interaction: UIPencilInteraction,
    didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze
  ) {
    var payload = posePayload(squeeze.hoverPose)
    payload["type"] = "squeeze"
    payload["phase"] = Self.phaseName(squeeze.phase)
    payload["preferred"] = Self.squeezeActionName()
    eventSink?(payload)
  }

  private func emitTap(pose: Any?) {
    var payload = posePayload(pose)
    payload["type"] = "tap"
    payload["preferred"] = Self.actionName(UIPencilInteraction.preferredTapAction)
    eventSink?(payload)
  }

  private func posePayload(_ pose: Any?) -> [String: Any] {
    if #available(iOS 17.5, *), let pose = pose as? UIPencilHoverPose {
      return [
        "x": pose.location.x,
        "y": pose.location.y,
        "z": pose.zOffset,
        "azimuth": pose.azimuthAngle,
        "altitude": pose.altitudeAngle,
        "roll": pose.rollAngle,
      ]
    }
    return ["x": 0, "y": 0, "z": 0, "azimuth": 0, "altitude": 0, "roll": 0]
  }

  private func playHaptic(at point: CGPoint) {
    if #available(iOS 17.5, *), let generator = canvasFeedback as? UICanvasFeedbackGenerator {
      generator.alignmentOccurred(at: point)
      return
    }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }

  private static func squeezeActionName() -> String {
    if #available(iOS 17.5, *) {
      return actionName(UIPencilInteraction.preferredSqueezeAction)
    }
    return "showContextualPalette"
  }

  private static func actionName(_ action: UIPencilPreferredAction) -> String {
    switch action {
    case .ignore: return "ignore"
    case .switchEraser: return "switchEraser"
    case .switchPrevious: return "switchPrevious"
    case .showColorPalette: return "showColorPalette"
    case .showInkAttributes: return "showInkAttributes"
    case .showContextualPalette: return "showContextualPalette"
    case .runSystemShortcut: return "runSystemShortcut"
    @unknown default: return "unknown"
    }
  }

  @available(iOS 17.5, *)
  private static func phaseName(_ phase: UIPencilInteraction.Phase) -> String {
    switch phase {
    case .began: return "began"
    case .changed: return "changed"
    case .ended: return "ended"
    case .cancelled: return "cancelled"
    @unknown default: return "ended"
    }
  }

  private static func keyView() -> UIView? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    return window?.rootViewController?.view
  }
}
