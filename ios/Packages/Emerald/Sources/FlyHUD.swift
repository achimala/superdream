import UIKit

// The chart is printed once per layout. Only the sight, route, and the
// participating Pokémon move. Flight timing follows emulated frames.
@MainActor private final class FlightGlass: UIView {
  private let print = UIImageView(),
    home = UIImageView(image: UIImage(systemName: "location.north.fill"))
  private let sight = UIView(), halo = UIView(), rider = UIImageView()
  private let line = CAShapeLayer(), wake = CAShapeLayer(), path = CAShapeLayer()
  private var published: (CGSize, Int)?
  private var lastSection: Int?
  private var page: FlyMap.Page?
  private weak var model: FlyMap?

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    layer.cornerRadius = 15
    layer.cornerCurve = .continuous
    print.clipsToBounds = true
    addSubview(print)
    for mark in [line, wake, path] {
      mark.fillColor = nil
      mark.lineCap = .round
      layer.addSublayer(mark)
    }
    line.strokeColor = arcadeInk.withAlphaComponent(0.64).cgColor
    line.lineWidth = 5
    path.strokeColor = arcadePaper.cgColor
    path.lineWidth = 1.8
    path.lineDashPattern = [2, 5]
    wake.strokeColor = arcadeGold.cgColor
    wake.lineWidth = 4
    wake.shadowColor = arcadeGold.cgColor
    wake.shadowOpacity = 0.82
    wake.shadowRadius = 5
    wake.shadowOffset = .zero
    for mark in [halo, sight, home, rider] {
      addSubview(mark)
      mark.layer.shadowColor = arcadeInk.cgColor
      mark.layer.shadowOffset = CGSize(width: 0, height: 1)
      mark.layer.shadowOpacity = 0.94
      mark.layer.shadowRadius = 2
    }
    home.tintColor = UIColor.white
    home.contentMode = .scaleAspectFit
    rider.contentMode = .scaleAspectFit
    rider.image = UIImage(systemName: "location.north.fill")
    rider.tintColor = arcadeGold
    sight.layer.borderWidth = 2
    halo.layer.borderWidth = 1.5
    halo.layer.borderColor = arcadePaper.cgColor
    accessibilityIdentifier = "Flight map"
    isAccessibilityElement = true
    accessibilityLabel = "Flight map"
    accessibilityHint = "Select a town with the destination buttons or the directional pad."
    accessibilityTraits = .image
    addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
  }
  required init?(coder: NSCoder) { fatalError() }

  @objc private func tap(_ sender: UITapGestureRecognizer) {
    guard unit > 0, let page, page.phase == FlyPicking, let model else { return }
    let p = sender.location(in: self)
    let x = p.x / unit - FlyChart.inset.x
    let y = p.y / unit - FlyChart.inset.y
    var tx = Int(x.rounded())
    var ty = Int(y.rounded())
    // A little tolerance near a town, including either half of a two-cell
    // town. Don't turn taps near the edge into an out-of-bounds move.
    var nearest: CGFloat = 0.88
    for pin in model.pins {
      let px = min(max(Int(x.rounded()), pin.x), pin.x + pin.width - 1)
      let py = min(max(Int(y.rounded()), pin.y), pin.y + pin.height - 1)
      let d = hypot(x - CGFloat(px), y - CGFloat(py))
      if d < nearest {
        nearest = d
        tx = px
        ty = py
      }
    }
    model.move(x: tx, y: ty)
  }
  private var unit: CGFloat { bounds.width / FlyChart.size.width }
  private func local(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x + FlyChart.inset.x) * unit, y: (p.y + FlyChart.inset.y) * unit)
  }
  func update(_ model: FlyMap?, page: FlyMap.Page?) {
    self.model = model
    self.page = page
    if page == nil {
      halo.layer.removeAllAnimations()
      print.image = nil
      published = nil
      lastSection = nil
    }
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, let model, unit > 0 else { return }
    if published?.0 != bounds.size || published?.1 != page.mask {
      print.frame = bounds
      print.image = UIGraphicsImageRenderer(size: bounds.size).image { ctx in
        var chart = FlyChart(ctx.cgContext, size: bounds.size)
        chart.printMap(model.pins, sections: model.sections, mask: page.mask)
      }
      published = (bounds.size, page.mask)
    }
    let from = local(page.home)
    let to = local(page.cursor)
    let selected = page.canFly || page.transit
    let compact = UIAccessibility.isReduceMotionEnabled
    if lastSection != page.section || sight.center != to {
      lastSection = page.section
      let size = min(max(15, unit * 1.47), unit * 2.2)
      for view in [sight, halo] {
        view.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        view.center = to
        view.layer.cornerRadius = size / 2
      }
    }
    sight.layer.borderColor = (selected ? arcadeGold : arcadePaper).cgColor
    if halo.layer.animationKeys() == nil && !compact {
      let a = CABasicAnimation(keyPath: "transform.scale")
      a.fromValue = 1
      a.toValue = 1.68
      let b = CABasicAnimation(keyPath: "opacity")
      b.fromValue = 0.95
      b.toValue = 0
      let pulse = CAAnimationGroup()
      pulse.animations = [a, b]
      pulse.duration = 1.2
      pulse.repeatCount = .infinity
      halo.layer.add(pulse, forKey: "signal")
    }
    halo.isHidden = compact || page.moving
    home.bounds = CGRect(x: 0, y: 0, width: unit, height: unit)
    home.center = from
    let showRoute = selected && from != to
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    for mark in [line, path, wake] { mark.isHidden = !showRoute }
    let dx = to.x - from.x
    let dy = to.y - from.y
    let control = CGPoint(
      x: from.x + dx / 2,
      y: max(unit * 0.45, min(from.y, to.y) - min(unit * 4, hypot(dx, dy) * 0.29)))
    let arc = UIBezierPath()
    arc.move(to: from)
    arc.addQuadCurve(to: to, controlPoint: control)
    for mark in [line, path, wake] { mark.path = arc.cgPath }
    let travel = page.progress
    wake.strokeEnd = travel
    path.strokeStart = travel
    let u = 1 - travel
    let center = CGPoint(
      x: from.x * u * u + 2 * u * travel * control.x + to.x * travel * travel,
      y: from.y * u * u + 2 * u * travel * control.y + to.y * travel * travel)
    let soaring = page.phase == FlyLift || page.phase == FlyCross || page.phase == FlyLand
    rider.isHidden = !soaring
    if soaring {
      let frame = CGFloat(page.age)
      let strength = page.phase == FlyLift ? min(1, max(0, (frame - 46) / 15)) : 1
      let side = unit * 1.62
      rider.bounds = CGRect(x: 0, y: 0, width: side, height: side)
      rider.center = compact ? to : center
      rider.alpha = strength
      let tangent = u * (control.y - from.y) + travel * (to.y - control.y)
      rider.transform = CGAffineTransform(rotationAngle: atan2(tangent, dx * 0.5) + .pi / 2)
      home.alpha = 1 - strength * 0.77
    } else {
      home.alpha = 1
    }
  }
}

extension FlyMap.Page {
  fileprivate var progress: CGFloat {
    if phase == FlyLand || phase == FlyCross { return 1 }
    if phase != FlyLift { return 0 }
    let t = min(1, max(0, (CGFloat(age) - 125) / 92))
    return t * t * (3 - 2 * t)
  }
}

final class FlyHUD: ArcadeBezel, UIScrollViewDelegate {
  private let edge = CAGradientLayer()
  private let glass = FlightGlass(), clouds = FlightSky()
  private let flight = FlightWindow()
  private var hadFlight = false
  private let cities = UIScrollView(), back = StartRow(), fly = StartRow()
  private let legendLabel = arcadeText(15, arcadeMint), route = arcadeText(20)
  private weak var model: FlyMap?
  private var page: FlyMap.Page?
  private var links = [(FlyMap.Pin, UIButton)]()

  override init(frame: CGRect) {
    super.init(frame: frame)
    for v in [glass, clouds, cities, back, fly, legendLabel, route] { addSubview(v) }
    addSubview(flight)
    edge.startPoint = CGPoint(x: 0, y: 0.5)
    edge.endPoint = CGPoint(x: 1, y: 0.5)
    edge.locations = [0, 0.065, 0.935, 1]
    cities.layer.mask = edge
    cities.delegate = self
    cities.showsHorizontalScrollIndicator = false
    cities.decelerationRate = .fast
    cities.alwaysBounceHorizontal = true
    back.configure(title: "Back", symbol: "arrow.uturn.backward", selected: false)
    back.addAction(UIAction { [weak self] _ in self?.model?.cancel() }, for: .touchUpInside)
    fly.addAction(
      UIAction { [weak self] _ in
        self?.model?.confirm()
        self?.feedback.impactOccurred(intensity: 0.7)
      }, for: .touchUpInside)
    route.textAlignment = .right
    legendLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .heavy)
    ledger.font = title.font.withSize(23)
    title.accessibilityIdentifier = "Fly prompt"
    ledger.accessibilityIdentifier = "Fly location"
  }
  required init?(coder: NSCoder) { fatalError() }

  override func arrange(_ layout: Layout, available: CGRect) {
    // As soon as the field is ready, portrait mode extends it behind
    // the deck. Keep the chart still for its last half-second of fade.
    if page?.transit == true && layout.mode == .portrait && frame.width == layout.screen.width
      && frame.height < layout.screen.height
    {
      return
    }
    super.arrange(layout, available: available)
  }
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    let clear = UIColor.clear.cgColor
    let solid = UIColor.black.cgColor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    edge.frame = cities.bounds
    edge.colors = [
      cities.bounds.minX > 1 ? clear : solid, solid, solid,
      cities.bounds.maxX < cities.contentSize.width - 1 ? clear : solid,
    ]
    CATransaction.commit()
  }
  private func buildStrip(_ model: FlyMap, page: FlyMap.Page) {
    for (_, view) in links { view.removeFromSuperview() }
    links = []
    var x: CGFloat = 0
    for pin in model.pins where pin.open(page.mask) {
      let button = UIButton(type: .custom)
      button.setTitle(pin.name, for: .normal)
      button.titleLabel?.font = title.font.withSize(17)
      button.contentHorizontalAlignment = .center
      button.setTitleColor(arcadePaper, for: .normal)
      button.setTitleColor(arcadeInk, for: .selected)
      button.layer.cornerRadius = 11
      button.layer.cornerCurve = .continuous
      button.layer.borderWidth = 1
      button.accessibilityIdentifier = "Select " + pin.name
      button.addAction(
        UIAction { [weak self] _ in
          self?.model?.move(x: pin.x, y: pin.y)
          self?.feedback.impactOccurred(intensity: 0.42)
        }, for: .touchUpInside)
      button.frame = CGRect(
        x: x, y: 0, width: max(70, ceil(button.intrinsicContentSize.width) + 28), height: 44)
      x = button.frame.maxX + 7
      cities.addSubview(button)
      links.append((pin, button))
    }
    cities.contentSize = CGSize(width: max(0, x - 7), height: 44)
    cities.contentOffset = .zero
  }
  private func emphasize(_ p: FlyMap.Page, scroll: Bool) {
    for (pin, button) in links {
      let active = pin.id == p.section
      button.isSelected = active
      button.backgroundColor = active ? arcadeGold : arcadePaper.withAlphaComponent(0.08)
      button.layer.borderColor =
        (active ? arcadePaper : arcadeMint.withAlphaComponent(0.36)).cgColor
      if active && scroll && !cities.isTracking && !cities.isDecelerating {
        cities.scrollRectToVisible(
          button.frame.insetBy(dx: -12, dy: 0), animated: !UIAccessibility.isReduceMotionEnabled)
      }
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let page, !area.isEmpty else { return }
    let spare = area.height - area.width * 17 / 30
    let strip = spare >= 112 || area.height > 285
    let legend = spare > 173
    let bottom: CGFloat = area.maxY
    let actionHeight: CGFloat = max(44, min(62, area.height * 0.139))
    let width = min(214, area.width / 2)
    back.frame = CGRect(
      x: area.midX - width - 1, y: bottom - actionHeight, width: width, height: actionHeight)
    fly.frame = back.frame.offsetBy(dx: width + 2, dy: 0)
    let gap: CGFloat = legend ? 10 : 3
    cities.frame = CGRect(
      x: area.minX, y: back.frame.minY - gap - 44, width: area.width, height: 44)
    let b = strip ? cities.frame.minY - gap : back.frame.minY
    let top = title.frame.maxY + gap
    let space = b - top - (legend ? 27 : 0)
    let chartWidth = min(area.width, max(88, space * 30 / 17))
    let h = chartWidth * 17 / 30
    glass.frame = CGRect(
      x: area.midX - chartWidth / 2, y: top + max(0, (space - h) * 0.43), width: chartWidth,
      height: h)
    let horizon = glass.frame.maxY + 8
    clouds.frame = CGRect(
      x: area.minX, y: horizon, width: area.width, height: max(1, bottom - horizon - 7))
    legendLabel.frame = CGRect(x: area.minX, y: b - 28, width: area.width * 0.42, height: 24)
    route.frame = CGRect(x: legendLabel.frame.maxX, y: b - 29, width: area.width * 0.58, height: 26)
    legendLabel.isHidden = !legend
    route.isHidden = !legend
    cities.isHidden = !strip
    scrollViewDidScroll(cities)
    emphasize(page, scroll: true)
  }

  func update(_ model: FlyMap?) {
    self.model = model
    guard let model, let p = model.page else {
      if page != nil {
        glass.update(nil, page: nil)
        clouds.clear()
        flight.clear()
        clipsToBounds = true
        hadFlight = false
        page = nil
        isHidden = true
      }
      return
    }
    let old = page
    guard old != p else { return }
    page = p
    if old == nil {
      if !p.transit { buildStrip(model, page: p) }
      setNeedsLayout()
    }
    isHidden = false
    isUserInteractionEnabled = p.phase == FlyPicking
    // The chart fits the controls. A flying player gets the whole scene.
    let canvas = superview.map { convert($0.bounds, from: $0) } ?? bounds
    flight.update(model, p, size: canvas.size)
    let flying = !flight.isHidden
    clipsToBounds = !flying
    if !p.transit { hadFlight = false }
    if flying {
      flight.frame = canvas
      hadFlight = true
    }
    let landing = p.phase == FlyLand
    // The field behind us does not have a player until the drop task
    // starts its first counter. Leave the chart on the original fade.
    let start: CGFloat = hadFlight ? 24 : 26
    let span: CGFloat = hadFlight ? 11 : 30
    let fade = landing ? max(0, min(1, (CGFloat(p.age) - start) / span)) : 0
    alpha =
      p.phase == FlyCancel ? max(0, 1 - CGFloat(p.age) / 24) : 1 - fade * fade * (3 - 2 * fade)
    glass.isHidden = !flight.isHidden
    title.isHidden = !flight.isHidden
    ledger.isHidden = !flight.isHidden
    if flight.isHidden && !(landing && hadFlight) {
      glass.update(model, page: p)
      clouds.update(p, sprite: model.portrait)
    } else {
      clouds.isHidden = true
    }
    if old?.phase != p.phase || old?.section != p.section || old?.canFly != p.canFly
      || old?.name != p.name || old?.mask != p.mask
    {
      title.text = p.transit ? "IN FLIGHT" : cartridgeText(emeraldAddress(0x085e_8cb4))
      ledger.text = p.name.isEmpty ? "HOENN" : p.name
      ledger.textColor = p.canFly || p.transit ? arcadeGold : arcadePaper
      if p.phase == FlyLand { title.text = "LANDING" }
      legendLabel.text = "HOENN   /   \(p.mask.nonzeroBitCount) OPEN"
      route.text = p.transit ? p.name : "Choose a destination"
      if p.mask != old?.mask && old != nil && !p.transit { buildStrip(model, page: p) }
      fly.configure(title: "Fly", symbol: "bird.fill", selected: p.canFly)
      fly.isEnabled = p.canFly
      if !p.canFly { fly.accessibilityTraits.insert(.notEnabled) }
      fly.alpha = p.canFly ? 1 : 0.46
      emphasize(p, scroll: p.canFly)
    }
    if p.transit {
      let amount = p.phase == FlyAccept ? max(0, 1 - CGFloat(p.age) / 19) : 0
      for v in [cities, back, fly, legendLabel, route] { v.alpha = amount }
    } else {
      for v in [cities, back, legendLabel, route] { v.alpha = 1 }
    }
  }
}
