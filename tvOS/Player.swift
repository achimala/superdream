import AVFAudio
import GameController
import SwiftUI

@main
struct SuperdreamTV: App {
  @StateObject private var player = TVPlayer()
  @Environment(\.scenePhase) private var phase

  var body: some Scene {
    WindowGroup {
      ZStack {
        Color.black.ignoresSafeArea()
        if player.running {
          if let image = player.frame {
            Image(decorative: image, scale: 1).interpolation(.none)
              .resizable().scaledToFit().ignoresSafeArea()
          }
          GameSurface()
        } else {
          LinearGradient(colors: [Color.indigo.opacity(0.55), .black],
                         startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
          VStack(spacing: 32) {
            Text("SUPERDREAM   /   CLASSIC").tracking(6).foregroundStyle(.mint)
            Text(player.started ? "Paused" : "Ready to play").font(.largeTitle.bold())
            HStack(spacing: 40) {
              Button(player.started ? "Resume" : "Play") { player.play() }
              if player.started {
                Button("Start") { player.play(pulse: 8) }
                Button("Select") { player.play(pulse: 4) }
                Button("L") { player.play(pulse: 512) }
                Button("R") { player.play(pulse: 256) }
              }
            }.padding()
            Text("Remote   •   Click for A, Play/Pause for B, Back for the pause menu")
            Text("Gamepad   •   D-pad or stick, A / B, X Select, Y Start, LB / RB, Menu to pause")
            Text("Test saves are temporary and may be cleared.").foregroundStyle(.secondary)
            if let message = player.message { Text(message).foregroundStyle(.orange) }
          }.font(.body).multilineTextAlignment(.center).padding(60)
        }
      }
      .onChange(of: phase) { _, state in
        if state != .active { player.pause() }
      }
    }
  }
}

// Keep controller B from also triggering tvOS Back. Restore normal focus navigation
// by removing this controller whenever the pause menu appears.
private struct GameSurface: UIViewControllerRepresentable {
  final class Gameplay: GCEventViewController {
    override var canBecomeFirstResponder: Bool { true }
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      becomeFirstResponder()
    }
  }
  func makeUIViewController(context: Context) -> Gameplay {
    let controller = Gameplay()
    controller.controllerUserInteractionEnabled = false
    return controller
  }
  func updateUIViewController(_ controller: Gameplay, context: Context) {}
}

@MainActor private final class TVPlayer: NSObject, ObservableObject {
  @Published var frame: CGImage?
  @Published var running = false
  @Published var message: String?
  private var session: Session?
  var started: Bool { session != nil }
  private var link: CADisplayLink?
  private var next = 0.0
  private var menuDown = false
  private var pulseFrames = 0
  private var pulseKey: Int32 = 0
  private var waitingForRelease = true
  private let engine = AVAudioEngine()

  override init() {
    super.init()
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let source = AVAudioSourceNode(format: format) { _, _, n, list in
      let channels = UnsafeMutableAudioBufferListPointer(list)
      guard channels.count == 2, let l = channels[0].mData, let r = channels[1].mData else {
        return -50
      }
      Session.drain(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), n)
      return 0
    }
    engine.attach(source)
    engine.connect(source, to: engine.mainMixerNode, format: format)
  }

  func play(pulse: Int32 = 0) {
    guard !running else { return }
    do {
      if session == nil {
        let library = Library(directory: URL.cachesDirectory, adapters: [])
        guard let file = ["gba", "gb", "gbc"].compactMap({
          Bundle.main.url(forResource: "Test", withExtension: $0, subdirectory: "TVGame")
        }).first else { message = "Run prepare.sh with a test cartridge first."; return }
        session = try library.open(library.add(file), classic: true)
      }
      message = session?.warnings.first
    } catch { message = error.localizedDescription; return }
    do {
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.playback, options: .mixWithOthers)
      try audio.setActive(true)
      try engine.start()
    } catch { NSLog("Audio unavailable: %@", error.localizedDescription) }
    next = 0
    pulseKey = pulse
    pulseFrames = 5
    waitingForRelease = true
    running = true
    let display = CADisplayLink(target: self, selector: #selector(draw))
    display.preferredFramesPerSecond = 60
    display.add(to: .main, forMode: .common)
    link = display
  }

  func pause() {
    guard running else { return }
    running = false
    link?.invalidate()
    link = nil
    engine.stop()
    menuDown = false
    do { try session?.save() }
    catch { message = "Quick resume failed. " + error.localizedDescription }
  }

  private func controls() -> Int32 {
    var keys: Int32 = 0
    var menu = false
    func direction(_ input: GCControllerDirectionPad) {
      if input.xAxis.value > 0.5 { keys |= 16 }
      if input.xAxis.value < -0.5 { keys |= 32 }
      if input.yAxis.value > 0.5 { keys |= 64 }
      if input.yAxis.value < -0.5 { keys |= 128 }
    }
    for controller in GCController.controllers() {
      guard let pad = controller.extendedGamepad else {
        guard let remote = controller.microGamepad else { continue }
        let ring = remote.dpads[GCInputDirectionalCardinalDpad]
        direction(ring ?? remote.dpad)
        let click = remote.buttons[GCInputDirectionalCenterButton] ?? remote.buttonA
        if click.isPressed { keys |= 1 }
        if remote.buttonX.isPressed { keys |= 2 }
        if remote.buttonMenu.isPressed { menu = true }
        continue
      }
      if pad.buttonMenu.isPressed { menu = true }
      if pad.buttonA.isPressed { keys |= 1 }
      if pad.buttonB.isPressed { keys |= 2 }
      if pad.buttonX.isPressed { keys |= 4 }
      if pad.buttonY.isPressed { keys |= 8 }
      if pad.rightShoulder.isPressed { keys |= 256 }
      if pad.leftShoulder.isPressed { keys |= 512 }
      direction(pad.dpad)
      direction(pad.leftThumbstick)
    }
    if keys == 0 { waitingForRelease = false }
    // Present on release so Back cannot also dismiss the new menu.
    if menuDown && !menu { pause() }
    menuDown = menu
    return waitingForRelease ? 0 : keys
  }

  @objc private func draw(_ display: CADisplayLink) {
    guard let session, running else { return }
    let time = display.targetTimestamp
    if time < next { return }
    if time - next > 0.05 { next = time }
    let pad = controls()
    guard running else { return }
    repeat {
      session.step(pad | (pulseFrames > 0 ? pulseKey : 0))
      if pulseFrames > 0 { pulseFrames -= 1 }
      next += 1 / session.rate
    } while next <= time
    guard let provider = CGDataProvider(data: session.display as CFData) else { return }
    frame = CGImage(width: session.width, height: session.height, bitsPerComponent: 8,
      bitsPerPixel: 32, bytesPerRow: session.width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}
