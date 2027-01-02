import UIKit

private final class PassGrounds: UIControl {
  var facilities = [FrontierPass.Facility]() { didSet { setNeedsDisplay() } }
  var chart: FrontierPassChart { FrontierPassChart(size: bounds.size) }
  private let player = UIImageView(image: UIImage(systemName: "location.north.circle.fill"))
  private let ring = CAShapeLayer()
  private var marked: Int?
  private var firstFrame: UInt32 = 0
  private var radius: CGFloat = 0

  override init(frame: CGRect) {
    super.init(frame: frame)
    contentMode = .redraw
    clipsToBounds = true
    layer.cornerRadius = 14
    layer.borderWidth = 1
    layer.borderColor = arcadeMint.withAlphaComponent(0.5).cgColor
    ring.fillColor = UIColor.clear.cgColor
    ring.strokeColor = arcadeGold.cgColor
    ring.lineCap = .round
    ring.lineWidth = 3
    ring.shadowColor = arcadeInk.cgColor
    ring.shadowOpacity = 1
    ring.shadowOffset = CGSize(width: 0, height: 1)
    ring.shadowRadius = 1
    layer.addSublayer(ring)
    player.tintColor = arcadePaper
    player.backgroundColor = arcadeInk
    player.bounds.size = CGSize(width: 18, height: 18)
    player.layer.cornerRadius = 9
    addSubview(player)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext(), chart.unit > 0 else { return }
    chart.printMap(c, facilities)
  }

  func mark(_ p: FrontierPass.Page) {
    mark(
      row: p.map ? p.row : nil, frame: p.frame, location: p.player, focused: p.focus == 1 && !p.map)
  }

  func mark(row: Int?, frame: UInt32, location: CGPoint? = nil, focused: Bool = false) {
    guard chart.unit > 0 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    player.isHidden = location == nil
    if let point = location { player.center = chart.project(point) }
    ring.isHidden = row == nil
    if let row {
      let r = chart.unit * 12
      if radius != r {
        radius = r
        let arc = CGMutablePath()
        arc.addArc(
          center: .zero, radius: r, startAngle: .pi * 0.85, endAngle: .pi * 2.15, clockwise: false)
        ring.path = arc
      }
      ring.position = chart.project(facilities[row].point)
      if marked != row {
        firstFrame = frame
        marked = row
      }
      let age = CGFloat(frame &- firstFrame)
      ring.strokeEnd = UIAccessibility.isReduceMotionEnabled ? 1 : min(1, (age + 1) / 9)
    } else {
      marked = nil
    }
    layer.borderColor =
      (focused ? arcadeGold : arcadeMint.withAlphaComponent(0.5)).cgColor
    layer.borderWidth = focused ? 2 : 1
  }
}

final class FrontierPassHUD: ArcadeBezel {
  private let grounds = PassGrounds()
  private let actions = (0..<3).map { _ in StartRow() }
  private let entries = (0..<7).map { _ in UIButton(type: .custom) }
  private let seals = (0..<7).map { _ in arcadeText(17) }
  private let note = arcadeText(17, arcadeMint), back = StartRow()
  private weak var model: FrontierPass?
  private var page: FrontierPass.Page?

  override init(frame: CGRect) {
    super.init(frame: frame)
    addSubview(grounds)
    addSubview(note)
    addSubview(back)
    note.numberOfLines = 3
    note.minimumScaleFactor = 0.65
    note.font = .systemFont(ofSize: 15, weight: .semibold)
    grounds.addTarget(self, action: #selector(pick(_:event:)), for: .touchUpInside)
    back.addAction(UIAction { [weak self] _ in self?.model?.back() }, for: .touchUpInside)
    for (i, row) in actions.enumerated() {
      addSubview(row)
      row.addAction(UIAction { [weak self] _ in self?.model?.open(i + 1) }, for: .touchUpInside)
    }
    for (i, button) in entries.enumerated() {
      addSubview(button)
      button.layer.cornerRadius = 8
      button.titleLabel?.font = title.font.withSize(19)
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.setTitleColor(arcadeInk, for: .selected)
      button.setTitleColor(arcadePaper, for: .normal)
      button.addAction(UIAction { [weak self] _ in self?.model?.select(i) }, for: .touchUpInside)
      let seal = seals[i]
      seal.textAlignment = .center
      seal.layer.borderWidth = 1
      seal.layer.borderColor = arcadePaper.withAlphaComponent(0.45).cgColor
      seal.isAccessibilityElement = true
      addSubview(seal)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  @objc private func pick(_ sender: UIControl, event: UIEvent) {
    guard let model, let p = page else { return }
    if !p.map {
      model.open(1)
      return
    }
    guard let touch = event.allTouches?.first else { return }
    let point = touch.location(in: grounds)
    if let i = grounds.chart.hit(point, model.facilities) { model.select(i) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard area.width > 0, area.height > 120 else { return }
    if let trip = model?.transit {
      grounds.bounds.size = CGSize(width: area.width, height: area.height - 94)
      grounds.center = CGPoint(x: area.midX, y: area.midY - 9)
      grounds.mark(row: trip.destination, frame: trip.frame)
      note.frame = CGRect(x: area.minX, y: area.maxY - 54, width: area.width, height: 54)
      return
    }
    guard let p = page else { return }
    let w = area.width
    let x = area.minX
    let y = area.minY + 38
    let foot = min(66, max(46, area.height * 0.16))
    let h = area.height - foot - 42
    let stacked = w < 455 && h > 240
    let side = stacked ? w : min(216, w * 0.4)
    let left = stacked ? w : w - side - 10
    let listHeight = stacked ? min(p.map ? 184 : 150, h * 0.46) : h
    let sealHeight = p.map ? 0 : min(44, h * 0.22)
    let mapHeight = h - sealHeight - (stacked ? listHeight + 6 : 0)
    grounds.bounds.size = CGSize(width: left, height: mapHeight)
    grounds.center = CGPoint(x: x + left / 2, y: y + mapHeight / 2)
    grounds.mark(p)
    let sx = area.maxX - side
    let sy = y + h - listHeight
    let columns = stacked || listHeight < 300 ? 2 : 1
    let rowHeight = listHeight / CGFloat(columns == 2 ? 4 : 7)
    for (i, button) in entries.enumerated() {
      let step = side / CGFloat(columns)
      button.frame = CGRect(
        x: sx + CGFloat(i % columns) * step + 1,
        y: sy + CGFloat(i / columns) * rowHeight + 1, width: step - 2, height: rowHeight - 2)
      if !p.map {
        let d = max(0, min(left / 7 - 3, sealHeight - 5))
        seals[i].frame = CGRect(
          x: x + left * (CGFloat(i) + 0.5) / 7 - d / 2,
          y: y + mapHeight + 4, width: d, height: d)
        seals[i].layer.cornerRadius = d / 2
      }
    }
    for (i, row) in actions.enumerated() {
      row.frame = CGRect(
        x: sx, y: sy + CGFloat(i) * listHeight / 3, width: side, height: listHeight / 3)
    }
    let width = min(155, w * 0.37)
    back.frame = CGRect(x: area.maxX - width, y: area.maxY - foot, width: width, height: foot)
    note.frame = CGRect(x: x, y: area.maxY - foot, width: w - width - 5, height: foot)
  }

  func update(_ model: FrontierPass?) {
    self.model = model
    if let model, let trip = model.transit {
      if page != nil || isHidden {
        page = nil
        isHidden = false
        grounds.facilities = model.facilities
        grounds.isEnabled = false
        grounds.alpha = 1
        back.isHidden = true
        for v in actions { v.isHidden = true }
        for v in seals { v.isHidden = true }
        for v in entries { v.isHidden = true }
        setNeedsLayout()
      }
      ledger.text = "\(trip.trainer)   ·   \(trip.points) BP"
      let scale: CGFloat
      if trip.recording {
        title.text = cartridgeText(emeraldAddress(0x085e_d90e)).uppercased()
        let pass = cartridgeText(0x085e_d984, until: 0xad).capitalized
        note.text =
          trip.destination.map { model.facilities[$0].name }
          ?? (trip.returning ? "Returning to " + pass : pass)
        scale = 1 + 0.06 * (1 - CGFloat(trip.stage) / 128)
      } else if let row = trip.destination {
        title.text = model.facilities[row].name
        note.text = model.facilities[row].detail
        scale = 0.98 + 0.012 * sin(CGFloat(trip.frame % 96) * .pi / 48)
      } else {
        title.text = cartridgeText(0x085e_d984, until: 0xad)
        note.text = "Returning to Start"
        scale = 1 - 0.025 * CGFloat(trip.stage)
      }
      let zoom = UIAccessibility.isReduceMotionEnabled ? 1 : scale
      grounds.transform = CGAffineTransform(scaleX: zoom, y: zoom)
      grounds.mark(row: trip.destination, frame: trip.frame)
      return
    }
    guard let model, let p = model.page else {
      if !isHidden {
        page = nil
        isHidden = true
        grounds.facilities = []
      }
      return
    }
    back.isHidden = false
    let old = page
    page = p
    isHidden = false
    if old == nil { grounds.facilities = model.facilities }
    if old?.map != p.map {
      title.text =
        p.map ? cartridgeText(0x085e_d93f, until: 0xad) : cartridgeText(0x085e_d984, until: 0xad)
      for v in actions { v.isHidden = p.map }
      for v in seals { v.isHidden = p.map }
      for v in entries { v.isHidden = !p.map }
      setNeedsLayout()
      layoutIfNeeded()
      back.paint(after: 0)
    }
    if p.map != old?.map || p.focus != old?.focus {
      back.configure(
        title: p.map ? "Pass" : "Close", symbol: "arrow.uturn.backward",
        selected: !p.map && p.focus == 4)
      ledger.textColor = !p.map && p.focus == 5 ? arcadeMint : arcadeGold
    }
    grounds.mark(p)
    let zoom = UIAccessibility.isReduceMotionEnabled ? 1 : 1 + (p.zoom - 1) * 0.05
    grounds.transform = CGAffineTransform(scaleX: zoom, y: zoom)
    grounds.alpha = p.closing ? 0.7 : 1
    if let old, old.map == p.map, old.ready == p.ready, old.moving == p.moving,
      old.row == p.row, old.focus == p.focus, old.trainer == p.trainer, old.points == p.points,
      old.symbols == p.symbols, old.record == p.record
    {
      return
    }
    ledger.text = "\(p.trainer)   ·   \(p.points) BP"
    let interactive = p.ready || p.moving
    back.isEnabled = interactive
    grounds.isEnabled = interactive
    if p.map {
      let facility = model.facilities[p.row]
      note.text = facility.detail
      for (i, button) in entries.enumerated() {
        let selected = i == p.row
        if old?.map != true {
          let name = model.facilities[i].shortName
          button.setTitle(name, for: .normal)
          button.accessibilityLabel = model.facilities[i].name
        }
        button.isEnabled = interactive
        button.isSelected = selected
        button.backgroundColor = selected ? arcadeGold : arcadePaper.withAlphaComponent(0.09)
      }
    } else {
      note.text = p.hint.isEmpty ? cartridgeText(emeraldAddress(0x085e_d91c)) + "   ·   \(p.points) BP" : p.hint
      for (i, seal) in seals.enumerated() {
        let rank = Int(p.symbols[i])
        let focused = (p.focus == 6 || p.focus == i + 7)
        seal.layer.borderWidth = focused ? 2 : 1
        seal.text = String(model.facilities[i].shortName.prefix(2))
        seal.textColor = rank == 0 ? arcadePaper.withAlphaComponent(0.5) : arcadeInk
        seal.backgroundColor = [UIColor.clear, arcadePaper, arcadeGold][rank]
        seal.layer.borderColor =
          (focused ? arcadeGold : arcadePaper.withAlphaComponent(0.45)).cgColor
        seal.accessibilityLabel =
          model.facilities[i].symbol + ", " + ["unearned", "silver", "gold"][rank]
      }
      for (i, row) in actions.enumerated() {
        row.isEnabled = p.ready && (i != 2 || p.record)
        row.alpha = i == 2 && !p.record ? 0.48 : 1
        if old?.map != false || old?.focus != p.focus || old?.record != p.record {
          row.configure(
            title: [
              "Map", cartridgeText(0x085e_cfab).capitalized,
              p.record ? cartridgeText(emeraldAddress(0x085e_d90e)) : "No Record",
            ][i],
            symbol: ["map.fill", "person.text.rectangle.fill", "play.rectangle.fill"][i],
            selected: p.focus == i + 1)
          if old?.map != false || p.focus == i + 1 { row.paint(after: 0.035 * Double(i)) }
        }
      }
    }
  }
}
