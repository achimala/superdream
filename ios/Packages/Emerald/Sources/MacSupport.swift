#if targetEnvironment(macCatalyst)
import Foundation
import GameController
import Metal
import QuartzCore

enum MacOptions {
  static let headless = false
  static let args = ProcessInfo.processInfo.arguments
  static var content: URL {
    (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Private")
  }
  static func value(_ flag: String) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
  }
}

enum MacScreen {
  static func submitted(_ drawable: CAMetalDrawable, on buffer: MTLCommandBuffer) {}
}

enum MacTuning {
  static let interactive = false
  static var secondary: (() -> Void)? = nil
  static func value(_ name: String, _ defaultValue: Float, _ range: ClosedRange<Float>) -> Float {
    defaultValue
  }
}

@MainActor
enum MacKeys {
  private static var lastKeys: Int32 = 0
  private static var hadStick = false

  static func merge(_ pad: inout Pad) {
    var keys: Int32 = 0
    var stickX: Float = 0
    var stickY: Float = 0

    if let kb = GCKeyboard.coalesced?.keyboardInput {
      if kb.button(forKeyCode: .keyZ)?.isPressed == true
        || kb.button(forKeyCode: .keyJ)?.isPressed == true
        || kb.button(forKeyCode: .spacebar)?.isPressed == true
      {
        keys |= 1
      }
      if kb.button(forKeyCode: .keyX)?.isPressed == true
        || kb.button(forKeyCode: .keyK)?.isPressed == true
        || kb.button(forKeyCode: .deleteOrBackspace)?.isPressed == true
      {
        keys |= 2
      }
      if kb.button(forKeyCode: .rightShift)?.isPressed == true
        || kb.button(forKeyCode: .tab)?.isPressed == true
      {
        keys |= 4
      }
      if kb.button(forKeyCode: .returnOrEnter)?.isPressed == true {
        keys |= 8
      }
      if kb.button(forKeyCode: .rightArrow)?.isPressed == true
        || kb.button(forKeyCode: .keyD)?.isPressed == true
      {
        keys |= 16
        stickX += 1
      }
      if kb.button(forKeyCode: .leftArrow)?.isPressed == true
        || kb.button(forKeyCode: .keyA)?.isPressed == true
      {
        keys |= 32
        stickX -= 1
      }
      if kb.button(forKeyCode: .upArrow)?.isPressed == true
        || kb.button(forKeyCode: .keyW)?.isPressed == true
      {
        keys |= 64
        stickY -= 1
      }
      if kb.button(forKeyCode: .downArrow)?.isPressed == true
        || kb.button(forKeyCode: .keyS)?.isPressed == true
      {
        keys |= 128
        stickY += 1
      }
      if kb.button(forKeyCode: .keyE)?.isPressed == true
        || kb.button(forKeyCode: .closeBracket)?.isPressed == true
      {
        keys |= 256
      }
      if kb.button(forKeyCode: .keyQ)?.isPressed == true
        || kb.button(forKeyCode: .openBracket)?.isPressed == true
      {
        keys |= 512
      }
    }

    for controller in GCController.controllers() {
      guard let gp = controller.extendedGamepad else { continue }
      if gp.buttonA.isPressed { keys |= 1 }
      if gp.buttonB.isPressed { keys |= 2 }
      if gp.buttonOptions?.isPressed == true { keys |= 4 }
      if gp.buttonMenu.isPressed { keys |= 8 }
      if gp.dpad.right.isPressed { keys |= 16 }
      if gp.dpad.left.isPressed { keys |= 32 }
      if gp.dpad.up.isPressed { keys |= 64 }
      if gp.dpad.down.isPressed { keys |= 128 }
      if gp.rightShoulder.isPressed { keys |= 256 }
      if gp.leftShoulder.isPressed { keys |= 512 }
      let sx = gp.leftThumbstick.xAxis.value
      let sy = -gp.leftThumbstick.yAxis.value
      if hypot(sx, sy) > 0.25 {
        stickX = sx
        stickY = sy
      }
    }

    let released = lastKeys & ~keys
    let newlyPressed = keys & ~lastKeys
    lastKeys = keys
    pad.keys = (pad.keys & ~released) | keys
    pad.taps |= newlyPressed
    if stickX != 0 || stickY != 0 {
      let len = hypot(stickX, stickY)
      pad.stick = len > 1 ? V2(stickX / len, stickY / len) : V2(stickX, stickY)
      hadStick = true
    } else if hadStick {
      pad.stick = .zero
      hadStick = false
    }
  }
}
#endif
