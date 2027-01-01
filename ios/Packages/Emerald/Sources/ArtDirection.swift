import simd

// Named values are shared by the game and footage. Only the desktop host
// can audition a change, and the shipping build folds each default to a literal.
enum ArtDirection {
  @inline(__always) private static func dial(
    _ name: String, _ value: Float, _ lo: Float, _ hi: Float
  ) -> Float {
    #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
      return MacTuning.value(name, value, lo...hi)
    #else
      return value
    #endif
  }

  static var fieldLens: Float { dial("field.lens", 1, 0.75, 1.55) }
  static var fieldRise: Float { dial("field.rise", 0, -0.35, 0.35) }
  static var battleLens: Float { dial("battle.lens", 1, 0.75, 1.55) }
  static var battleRise: Float { dial("battle.rise", 0, -0.35, 0.35) }
  static var throwLens: Float { dial("throw.lens", 1, 0.75, 1.55) }
  static var throwRise: Float { dial("throw.rise", 0, -0.35, 0.35) }
  static var flightLens: Float { dial("flight.lens", 1, 0.75, 1.4) }
  static var flightRise: Float { dial("flight.rise", 0, -0.22, 0.32) }
  static var machineLens: Float { dial("machine.lens", 1, 0.8, 1.3) }
  static var machineRise: Float { dial("machine.rise", 0, -0.25, 0.25) }
  static var crest: Float { dial("surf.crest", 1, 0, 1.5) }
  static var foam: Float { dial("surf.foam", 1, 0, 1.5) }
  static var echo: Float { dial("shine.reflection", 1, 0, 2) }
  static var shade: Float { dial("shine.shade", 1, 0, 1.1) }
  static var flash: Float { dial("shine.flash", 1, 0, 1.25) }
  static var sweep: Float { dial("shine.sweep", 1, 0.65, 1.5) }

  @inline(__always) static func compose(_ view: simd_float4x4, lens: Float, rise: Float)
    -> simd_float4x4
  {
    if lens == 1 && rise == 0 { return view }
    var projection = matrix_identity_float4x4
    projection.columns.0.x = lens
    projection.columns.1.y = lens
    projection.columns.3.y = rise
    return projection * view
  }
}
