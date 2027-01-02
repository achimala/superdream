import UIKit

private let chalk = UIColor(red: 1, green: 0.977, blue: 0.916, alpha: 1)
private let yellow = UIColor(red: 1, green: 0.812, blue: 0.295, alpha: 1)

// Only app-owned controls are translated here. Trainer names, dialogue and
// item labels remain cartridge text. The language follows the game.
struct FieldMenuLabels {
  let bag, save, option, retire, rest, exit: String
  let pockets: [String]
  let backToField: String
  let fight, run, yes, no, next, choosePartner, chooseMove: String
  let confirmPartner, action: (String) -> String
  var commands: [String] { [fight, bag, "Pokémon", run] }
  var answers: [String] { [yes, no] }

  static var current: FieldMenuLabels {
    switch emeraldCode() {
    case 0x44455042: // BPED
      return .init(bag: "Beutel", save: "Sichern", option: "Optionen", retire: "Aufgeben",
                   rest: "Pause", exit: "Zurück",
                   pockets: ["Items", "Pokébälle", "TMs & VMs", "Beeren", "Basis-Items"],
                   backToField: "Zurück zum Spiel.",
                   fight: "Kampf", run: "Flucht", yes: "Ja", no: "Nein", next: "Weiter",
                   choosePartner: "Wähle einen Partner", chooseMove: "Wähle eine Attacke",
                   confirmPartner: { "\($0) wählen?" }, action: { "Was soll \($0) tun?" })
    case 0x46455042: // BPEF
      return .init(bag: "Sac", save: "Sauver", option: "Options", retire: "Abandonner",
                   rest: "Pause", exit: "Retour",
                   pockets: ["Objets", "Poké Balls", "CT & CS", "Baies", "Objets rares"],
                   backToField: "Retour au jeu.",
                   fight: "Attaque", run: "Fuite", yes: "Oui", no: "Non", next: "Suite",
                   choosePartner: "Choisis un partenaire", chooseMove: "Choisis une attaque",
                   confirmPartner: { "Choisir \($0) ?" }, action: { "Que doit faire \($0) ?" })
    case 0x53455042: // BPES
      return .init(bag: "Mochila", save: "Guardar", option: "Opciones", retire: "Retirarse",
                   rest: "Descansar", exit: "Salir",
                   pockets: ["Objetos", "Poké Balls", "MT y MO", "Bayas", "Objetos clave"],
                   backToField: "Volver al juego.",
                   fight: "Luchar", run: "Huir", yes: "Sí", no: "No", next: "Continuar",
                   choosePartner: "Elige un compañero", chooseMove: "Elige un movimiento",
                   confirmPartner: { "¿Elegir a \($0)?" }, action: { "¿Qué hará \($0)?" })
    case 0x49455042: // BPEI
      return .init(bag: "Zaino", save: "Salva", option: "Opzioni", retire: "Ritirati",
                   rest: "Riposa", exit: "Esci",
                   pockets: ["Strumenti", "Poké Ball", "MT e MN", "Bacche", "Strumenti base"],
                   backToField: "Torna al gioco.",
                   fight: "Lotta", run: "Fuga", yes: "Sì", no: "No", next: "Continua",
                   choosePartner: "Scegli un compagno", chooseMove: "Scegli una mossa",
                   confirmPartner: { "Scegli \($0)?" }, action: { "Cosa farà \($0)?" })
    default:
      return .init(bag: "Bag", save: "Save", option: "Option", retire: "Retire",
                   rest: "Rest", exit: "Exit",
                   pockets: ["Items", "Poké Balls", "TMs & HMs", "Berries", "Key Items"],
                   backToField: "Return to the field.",
                   fight: "Fight", run: "Run", yes: "Yes", no: "No", next: "Continue",
                   choosePartner: "Choose a partner", chooseMove: "Choose a move",
                   confirmPartner: { "Choose \($0)?" }, action: { "What will \($0) do?" })
    }
  }
}

final class StartRow: UIButton {
  private let glyph = UIImageView(), text = UILabel(), tick = UIImageView()
  private var stamped = false
  private let inkwell = UIColor(red: 0.027, green: 0.055, blue: 0.097, alpha: 0.94)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.27
    layer.shadowRadius = 2
    layer.shadowOffset = CGSize(width: 1, height: 3)
    for view in [glyph, text, tick] {
      view.isUserInteractionEnabled = false
      addSubview(view)
    }
    text.textColor = chalk
    text.adjustsFontSizeToFitWidth = true
    glyph.contentMode = .scaleAspectFit
    tick.contentMode = .scaleAspectFit
    tick.image = UIImage(
      systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(weight: .black))
    tick.tintColor = yellow
  }

  required init?(coder: NSCoder) { fatalError() }

  func configure(_ action: UInt8, trainer: String, selected: Bool) {
    let labels = FieldMenuLabels.current
    let item: (String, String)
    switch action {
    case 0: item = ("Pokédex", "book.closed.fill")
    case 1: item = ("Pokémon", "pawprint.fill")
    case 2, 12: item = (labels.bag, "backpack.fill")
    case 3: item = ("PokéNav", "location.north.circle.fill")
    case 4: item = (trainer, "person.text.rectangle.fill")
    case 5: item = (labels.save, "square.and.arrow.down.fill")
    case 6: item = (labels.option, "slider.horizontal.3")
    case 8, 11: item = (labels.retire, "flag.checkered")
    case 10: item = (labels.rest, "moon.zzz.fill")
    default: item = (labels.exit, "arrow.uturn.backward")
    }
    configure(title: item.0, symbol: item.1, selected: selected)
    if action == 4 {
      text.text = trainer
      accessibilityIdentifier = "Trainer card"
    }
  }

  func configure(title: String, symbol: String, selected: Bool) {
    text.text = title.uppercased()
    accessibilityIdentifier = title
    accessibilityLabel = title
    accessibilityTraits = selected ? [.button, .selected] : .button
    glyph.image = UIImage(
      systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
    glyph.tintColor = selected ? yellow : chalk.withAlphaComponent(0.78)
    tick.isHidden = !selected
    if selected != stamped {
      stamped = selected
      setNeedsDisplay()
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let inset = min(25, w * 0.11)
    let icon = min(22, h * 0.36)
    glyph.frame = CGRect(x: inset, y: (h - icon) / 2, width: icon, height: icon)
    let x = glyph.frame.maxX + 10
    text.frame = CGRect(x: x, y: 0, width: w - x - 35, height: h)
    text.font =
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: min(27, h * 0.46))
      ?? .boldSystemFont(ofSize: 20)
    tick.frame = CGRect(x: w - 32, y: (h - 14) / 2, width: 12, height: 14)
  }

  override func draw(_ rect: CGRect) {
    let w = bounds.width
    let h = bounds.height
    guard w > 50, h > 20, let c = UIGraphicsGetCurrentContext() else { return }
    let stroke = UIBezierPath()
    stroke.move(to: CGPoint(x: 13, y: 7))
    stroke.addQuadCurve(to: CGPoint(x: w - 3, y: 2), controlPoint: CGPoint(x: w * 0.42, y: 1))
    stroke.addLine(to: CGPoint(x: w - 9, y: h * 0.34))
    stroke.addLine(to: CGPoint(x: w - 6, y: h * 0.31))
    stroke.addLine(to: CGPoint(x: w - 15, y: h - 7))
    stroke.addQuadCurve(to: CGPoint(x: 2, y: h - 3), controlPoint: CGPoint(x: w * 0.44, y: h - 6))
    stroke.addLine(to: CGPoint(x: 7, y: h * 0.68))
    stroke.addLine(to: CGPoint(x: 4, y: h * 0.7))
    stroke.close()
    layer.shadowPath = stroke.cgPath
    let base = stamped ? UIColor(red: 0.84, green: 0.044, blue: 0.18, alpha: 1) : inkwell
    let edge =
      stamped
      ? UIColor(red: 1, green: 0.25, blue: 0.18, alpha: 1)
      : UIColor(red: 0.055, green: 0.119, blue: 0.173, alpha: 0.96)
    c.saveGState()
    stroke.addClip()
    if let gradient = CGGradient(
      colorsSpace: nil, colors: [edge.cgColor, base.cgColor] as CFArray, locations: nil)
    {
      c.drawLinearGradient(
        gradient, start: .zero, end: CGPoint(x: w * 0.69, y: h),
        options: .drawsAfterEndLocation)
    }
    c.restoreGState()
    for i in 0..<4 {
      let y = CGFloat(i) * 0.8
      let filament = UIBezierPath()
      filament.move(to: CGPoint(x: 1 + CGFloat(i * 12), y: h - y))
      filament.addQuadCurve(
        to: CGPoint(x: w - CGFloat(18 + i * 9), y: h - 6 - y),
        controlPoint: CGPoint(x: 0.46 * w, y: h - 5 - y))
      filament.addLine(to: CGPoint(x: 36, y: h - y - 2))
      filament.close()
      (stamped && i == 0 ? yellow : base).setFill()
      filament.fill()
    }
  }

  // Wipe only the row's painted pixels. The uneven leading edge stays
  // transparent between rows, including beyond the dry outside bristles.
  func paint(after delay: Double) {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let mask = CAShapeLayer()
    let w = bounds.width
    let h = bounds.height
    let curve = UIBezierPath()
    curve.move(to: CGPoint(x: -w - 38, y: -6))
    for (i, offset) in [0, 14, 5, 21, 19, 29, 14, 16, 4, 8, 0].enumerated() {
      curve.addLine(to: CGPoint(x: CGFloat(offset), y: (h + 12) * CGFloat(i) / 10 - 6))
    }
    curve.addLine(to: CGPoint(x: -w - 38, y: h + 6))
    curve.close()
    mask.path = curve.cgPath
    mask.position.x = w + 7
    let load = CABasicAnimation(keyPath: "position.x")
    load.fromValue = -34
    load.toValue = w + 7
    load.beginTime = CACurrentMediaTime() + delay
    load.duration = 0.30
    load.fillMode = .backwards
    load.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.28, 0.55, 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak self] in
      if self?.layer.mask === mask { self?.layer.mask = nil }
    }
    layer.mask = mask
    mask.add(load, forKey: "ink")
    CATransaction.commit()
  }
}

final class StartHUD: UIView {
  private let shade = CAGradientLayer()
  private let caption = UILabel()
  private let buttons = (0..<8).map { _ in StartRow() }
  private let feedback = UIImpactFeedbackGenerator(style: .soft)
  private var space = CGRect.zero
  private var last: StartMenuPage?
  private weak var menu: StartMenu?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.4).cgColor]
    shade.startPoint = CGPoint(x: 0, y: 0.48)
    shade.endPoint = CGPoint(x: 1, y: 0.59)
    layer.addSublayer(shade)
    caption.isHidden = true
    caption.textColor = yellow
    caption.textAlignment = .center
    caption.font =
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 18) ?? .boldSystemFont(ofSize: 17)
    caption.adjustsFontSizeToFitWidth = true
    caption.layer.shadowColor = UIColor.black.cgColor
    caption.layer.shadowOpacity = 0.85
    caption.layer.shadowOffset = CGSize(width: 0, height: 1)
    caption.layer.shadowRadius = 2
    addSubview(caption)
    for (i, button) in buttons.enumerated() {
      addSubview(button)
      button.addAction(
        UIAction { [weak self] _ in
          self?.feedback.impactOccurred(intensity: 0.5)
          self?.menu?.select(row: i)
        }, for: .touchUpInside)
    }
  }

  required init?(coder: NSCoder) { fatalError() }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    buttons.contains { !$0.isHidden && $0.frame.contains(point) }
  }

  func arrange(_ layout: Layout, safe: UIEdgeInsets) {
    frame = layout.screen
    space = bounds.insetBy(dx: 9, dy: 12)
    if layout.mode == .field {
      space = bounds.inset(by: safe)
      let reserved = min(160, space.width * 0.24)
      space = space.insetBy(dx: reserved, dy: 0)
      space.origin.y += 59
      space.size.height -= 63
    } else if layout.mode != .table {
      space.origin.y += safe.top
      space.size.height -= safe.top
    }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    shade.frame = bounds
    guard let page = last else { return }
    let count = page.rows.count
    let head: CGFloat = page.caption == nil ? 0 : 26
    let columns = space.height - head < CGFloat(count) * 47 && space.width >= 244 ? 2 : 1
    let rows = (count + columns - 1) / columns
    let w = min(226, space.width / CGFloat(columns))
    let h = min(61, (space.height - head) / CGFloat(rows))
    let top = space.midY + (head - CGFloat(rows) * h) / 2
    caption.frame = CGRect(
      x: space.maxX - w * CGFloat(columns), y: top - head, width: w * CGFloat(columns), height: head
    )
    for i in page.rows.indices {
      let col = i / rows
      let row = i % rows
      let x = space.maxX - CGFloat(columns - col) * w
      buttons[i].frame = CGRect(x: x, y: top + CGFloat(row) * h, width: w, height: h)
    }
  }

  func update(_ model: StartMenu?) {
    menu = model
    guard let page = model?.page else {
      if !isHidden {
        isHidden = true
        last = nil
      }
      return
    }
    guard last != page else { return }
    let opening = last == nil
    if last?.rows != page.rows { setNeedsLayout() }
    caption.text = page.caption?.uppercased()
    caption.isHidden = page.caption == nil
    last = page
    isHidden = false
    for (i, button) in buttons.enumerated() {
      button.isHidden = i >= page.rows.count
      guard !button.isHidden else { continue }
      button.isUserInteractionEnabled = !page.departing
      button.configure(page.rows[i], trainer: page.trainer, selected: page.cursor == i)
    }
    if opening {
      setNeedsLayout()
      layoutIfNeeded()
      for i in page.rows.indices { buttons[i].paint(after: Double(i) * 0.019) }
    }
  }
}
