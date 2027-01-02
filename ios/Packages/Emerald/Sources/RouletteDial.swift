import CoreGraphics
import Foundation

extension Roulette.Page {
  var footer: (message: String, action: Roulette.Action) {
    switch phase {
    case WheelEmpty:
      return (notice, .next)
    case WheelReplay:
      return (cartridgeText(emeraldAddress(0x082a_5c13)), .play)
    case WheelGuide:
      return ("Choose a square, row, or column.", .next)
    case WheelHit:
      return (multiplier == 12 ? cartridgeText(emeraldAddress(0x082a_5bd7)) : cartridgeText(emeraldAddress(0x082a_5bcb)), .next)
    case WheelMiss:
      return (cartridgeText(emeraldAddress(0x082a_5be0), until: 0xab) + ".", .next)
    case WheelReset:
      return (cartridgeText(emeraldAddress(0x082a_5c21)), .next)
    case WheelPay:
      let won = cartridgeText(emeraldAddress(0x082a_5bef), until: 0xfd)
      return (won + String(wager * multiplier) + cartridgeText(0x082a_5bfc), .next)
    case WheelBet:
      return (
        multiplier == 0 ? "Occupied" : "×\(multiplier)    /    \(multiplier*wager) COINS", .wager
      )
    default:
      return ("\(wager) C    ×    \(multiplier)", .next)
    }
  }

  var angle: CGFloat {
    // Average four quarter-turn vectors to damp integer quantization of a single
    // sprite at the original display resolution.
    let x = Int(positions[0]) - Int(positions[12]) + Int(positions[7]) - Int(positions[19])
    let y = Int(positions[1]) - Int(positions[13]) - Int(positions[6]) + Int(positions[18])
    return atan2(CGFloat(y), CGFloat(x))
  }

  func ball(_ i: Int, in bounds: CGRect) -> CGPoint? {
    guard visible & (1 << (12 + i)) != 0 else { return nil }
    let scale = bounds.width / 140
    return CGPoint(
      x: bounds.midX + scale * CGFloat(positions[24 + i * 2]),
      y: bounds.midY + scale * CGFloat(positions[25 + i * 2]))
  }
}

enum RouletteDial {
  static let pockets = [6, 12, 18, 9, 11, 17, 8, 14, 16, 7, 13, 19]

  static func draw(
    _ context: CGContext, diameter: CGFloat, symbols: [CGImage], rows: [CGColor],
    ink: CGColor, paper: CGColor
  ) {
    guard symbols.count == 4 else { return }
    let gold = rows[1]
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: diameter / 2, y: diameter / 2)
    context.scaleBy(x: diameter / 140, y: diameter / 140)
    context.interpolationQuality = .none
    func disc(_ r: CGFloat, _ color: CGColor) {
      context.setFillColor(color)
      context.fillEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
    }
    // Concentric bevels keep the lighting stable as the cached dial turns.
    let brass = CGColor(red: 0.64, green: 0.32, blue: 0.09, alpha: 1)
    let copper = CGColor(red: 0.35, green: 0.13, blue: 0.09, alpha: 1)
    let enamel = CGColor(red: 0.11, green: 0.13, blue: 0.22, alpha: 1)
    let metal = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [copper, brass, gold, paper, gold, brass] as CFArray,
      locations: [0, 0.24, 0.47, 0.7, 0.86, 1])!
    func bezel(_ radius: CGFloat, _ width: CGFloat) {
      disc(radius + 0.65, ink)
      context.drawRadialGradient(
        metal, startCenter: .zero, startRadius: radius - width, endCenter: .zero,
        endRadius: radius, options: [])
      disc(radius - width, enamel)
    }
    bezel(69, 3.5)
    disc(63, ink)
    for t in 0..<60 {
      context.saveGState()
      context.rotate(by: CGFloat(t) * .pi / 30)
      if t % 5 == 0 {
        context.addLines(between: [
          CGPoint(x: 0, y: -65.5), CGPoint(x: 1.6, y: -63.5),
          CGPoint(x: 0, y: -59.5), CGPoint(x: -1.6, y: -63.5),
        ])
        context.setFillColor(gold)
        context.fillPath()
      } else {
        context.setFillColor(gold.copy(alpha: 0.6)!)
        context.fill(CGRect(x: -0.4, y: -65.5, width: 0.8, height: 2))
      }
      context.restoreGState()
    }
    disc(59, brass)
    disc(58.25, ink)
    // Clockwise order of the live wheel sprites. The positions differ
    // from the order of the rows in the wager grid.
    for (i, cell) in pockets.enumerated() {
      context.saveGState()
      context.rotate(by: CGFloat(i) * .pi / 6 + .pi / 2)
      context.move(to: .zero)
      context.addArc(
        center: .zero, radius: 57, startAngle: -.pi / 2 - 0.248, endAngle: -.pi / 2 + 0.248,
        clockwise: false)
      context.closePath()
      context.setFillColor(rows[cell / 5])
      context.fillPath()
      // A narrow ink shadow where the enamel slips under the outer lip.
      context.addArc(
        center: .zero, radius: 56, startAngle: -.pi / 2 - 0.248, endAngle: -.pi / 2 + 0.248,
        clockwise: false)
      context.setStrokeColor(ink.copy(alpha: 0.26)!)
      context.setLineWidth(2)
      context.strokePath()
      context.scaleBy(x: 1, y: -1)
      context.draw(symbols[cell % 5 - 1], in: CGRect(x: -9, y: 37, width: 18, height: 18))
      context.restoreGState()
    }
    bezel(36, 1.5)
    for i in 0..<12 {
      context.saveGState()
      context.rotate(by: CGFloat(i) * .pi / 6)
      let well = CGRect(x: -6.2, y: -34.2, width: 12.4, height: 12.4)
      let color = rows[i % 3 + 1]
      context.setFillColor(color.copy(alpha: 0.72)!)
      context.fillEllipse(in: well)
      context.setFillColor(ink)
      context.fillEllipse(in: well.insetBy(dx: 0.55, dy: 0.55))
      context.setFillColor(color.copy(alpha: 0.24)!)
      context.fillEllipse(in: well.insetBy(dx: 1.4, dy: 1.4).offsetBy(dx: 0, dy: 0.65))
      context.restoreGState()
    }
    bezel(21, 3.5)
    disc(15.5, ink)
    for i in 0..<4 {
      context.saveGState()
      context.rotate(by: CGFloat(i) * .pi / 2)
      context.setFillColor(copper)
      context.fill(CGRect(x: -2.3, y: -12, width: 4.6, height: 12))
      context.setFillColor(gold)
      context.fill(CGRect(x: -1.6, y: -12, width: 3.2, height: 12))
      context.fillEllipse(in: CGRect(x: -2.8, y: -14, width: 5.6, height: 5.6))
      context.setFillColor(paper)
      context.fill(CGRect(x: -1.3, y: -11, width: 0.95, height: 6))
      context.fillEllipse(in: CGRect(x: -1.7, y: -13, width: 2.3, height: 2.3))
      context.restoreGState()
    }
    bezel(7, 2.5)
    disc(4, CGColor(red: 0.83, green: 0.05, blue: 0.16, alpha: 1))
    context.setFillColor(paper)
    context.fillEllipse(in: CGRect(x: -2, y: -2, width: 2.4, height: 2.4))
  }
}

// Keep space for the wheel when the handheld controls leave a short viewport.
struct RouletteBoard {
  let footer, width, height: CGFloat
  let origin: CGPoint
  let dial: CGRect

  init(_ area: CGRect) {
    footer = area.height >= 336 ? 82 : 53
    let field = CGRect(
      x: area.minX, y: area.minY + 38, width: area.width, height: area.height - 38 - footer)
    let side = area.width > area.height || field.height < 250
    width = min(
      65,
      side
        ? min(field.width / 6.8, max(44, field.width * 0.114), max(44, field.height / 4))
        : field.width / 5)
    height = min(width, side ? field.height / 4 : max(44, field.height / 6.4))
    let space = side ? field.width - width * 5 : field.height - height * 4
    let d = max(0, min(side ? field.height : field.width, space - 6))
    let center =
      side
      ? CGPoint(x: field.minX + space / 2, y: field.midY)
      : CGPoint(x: field.midX, y: field.minY + space / 2)
    dial = CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
    origin =
      side
      ? CGPoint(x: field.minX + space, y: field.midY - 2 * height)
      : CGPoint(x: field.midX - 2.5 * width, y: field.maxY - 4 * height)
  }
}
