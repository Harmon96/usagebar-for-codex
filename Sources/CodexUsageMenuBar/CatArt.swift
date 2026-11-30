import AppKit

enum CatDesktopPose: String, CaseIterable, Equatable, Sendable {
  case idle, walking, grooming, rolling, chasing, carried, petted
}

// Each cell is one pixel of original artwork. Shapes and markings are rendered
// directly from the catalog so every variant is available without a download.
@MainActor
enum CatArt {
  static let carriedGrabPoint = CGPoint(x: 12.0 / 24, y: 5.0 / 24)

  private static let images: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 384
    return cache
  }()

  static func image(
    kind: CatKind?, coat: Int, adult: Bool, shiny: Bool, frame: Int = 0, size: CGFloat = 48,
    pose: CatDesktopPose = .idle
  ) -> NSImage {
    let phase = frame & 3
    let coatIndex = min(max(0, coat), max(0, (kind?.artworkCoats.count ?? 1) - 1))
    let style = kind == nil ? .idle : pose
    let key = "\(kind?.id ?? "box")/\(coatIndex)/\(adult)/\(shiny)/\(phase)/\(size)/\(style.rawValue)" as NSString
    if let cached = images.object(forKey: key) { return cached }

    let sprites =
      kind.flatMap { kind -> PixelSprite? in
        guard kind.artworkCoats.indices.contains(coatIndex) else { return nil }
        let coat = kind.artworkCoats[coatIndex]
        switch style {
        case .idle, .grooming, .petted:
          return renderCat(kind, coat: coat, adult: adult, shiny: shiny, phase: phase, pose: style)
        case .walking, .chasing:
          return renderStride(kind, coat: coat, adult: adult, shiny: shiny, phase: phase, chasing: style == .chasing)
        case .rolling:
          return renderRoll(kind, coat: coat, adult: adult, shiny: shiny, phase: phase)
        case .carried:
          return renderCarried(kind, coat: coat, adult: adult, shiny: shiny, phase: phase)
        }
      } ?? renderBox(phase: phase)
    let image = sprites.image(size: size)
    images.setObject(image, forKey: key)
    return image
  }

  static func butterfly(frame: Int, size: CGFloat = 24) -> NSImage {
    let phase = frame & 3
    let key = "butterfly/\(phase)/\(size)" as NSString
    if let cached = images.object(forKey: key) { return cached }
    var wings = PixelSprite()
    let inset = [0, 2, 1, 3][phase]
    let top: [ClosedRange<Int>] = [2...5, 1...6, 0...6, 0...6, 1...6, 3...6]
    let bottom: [ClosedRange<Int>] = [2...5, 1...5, 1...4, 2...3]
    for (dx, mirror) in [(0, false), (23, true)] {
      func wing(_ spans: [ClosedRange<Int>], y: Int, color: UInt32) {
        for (row, span) in spans.enumerated() {
          for column in span where column >= inset {
            let offset = 5 + column
            wings.set(mirror ? dx - offset : offset, y + row, color)
          }
        }
      }
      wing(top, y: 7 - phase % 2, color: 0xE9AA72)
      wing(bottom, y: 12 - phase % 2, color: 0xBE7395)
      let detail = 8 + inset
      wings.set(mirror ? dx - detail : detail, 9 - phase % 2, 0xFFE6AA)
      wings.set(mirror ? dx - detail : detail, 13 - phase % 2, 0xF4B6BA)
    }
    var sprite = PixelSprite()
    sprite.stamp(wings, edged: outline)
    sprite.rect(x: 11, y: 9 - phase % 2, width: 2, height: 6, color: 0x67516F)
    sprite.set(10, 7 - phase % 2, outline)
    sprite.set(13, 7 - phase % 2, outline)
    sprite.set(9, 6 - phase % 2, outline)
    sprite.set(14, 6 - phase % 2, outline)
    let image = sprite.image(size: size)
    images.setObject(image, forKey: key)
    return image
  }

  static func ball(size: CGFloat) -> NSImage {
    let key = "ball/\(size)" as NSString
    if let cached = images.object(forKey: key) { return cached }

    var round = PixelSprite()
    let rows = [5...10, 3...12, 2...13, 1...14, 1...14] + Array(repeating: 0...15, count: 6)
    round.rows(rows + rows.reversed(), x: 4, y: 1, color: 0xF68D5D)
    round.tint(Rect(x: 4, y: 13, width: 16, height: 9), color: 0xC94D50)
    round.rect(x: 8, y: 5, width: 6, height: 2, color: 0xFFE9B0)
    round.rect(x: 7, y: 7, width: 4, height: 2, color: 0xFFC17A)
    var sprite = PixelSprite()
    sprite.stamp(round, edged: outline)
    let image = sprite.image(size: size)
    images.setObject(image, forKey: key)
    return image
  }

  private static let outline: UInt32 = 0x443449
  private static let glint: UInt32 = 0xFFF3BD

  private static func renderCat(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int, pose: CatDesktopPose
  ) -> PixelSprite {
    let traits = kind.traits
    let floating = kind.fantasy == .ghost ? 1 + phase / 3 : 0
    let grooming = pose == .grooming
    let petted = pose == .petted
    let licking = grooming && (phase == 1 || phase == 2)
    let relaxed = petted ? 2 + phase % 2 : 0
    let headY = (adult ? 4 : 7) + (traits.contains(.shortLegs) || licking ? 1 : 0) - floating + relaxed
    let headX = (traits.contains(.round) || grooming ? 3 : 4)
    let bodyY = (adult ? 10 : 13) - floating + (petted ? 1 : 0)
    let (base, marks, lighter, shade) = colors(coat, shiny: shiny)

    var sprite = PixelSprite()
    sprite.rect(x: 4, y: 21, width: 15, height: 1, color: 0x9A879F)
    sprite.rect(x: 6, y: 22, width: 12, height: 1, color: 0xBAAABF)
    if let effect = kind.fantasy {
      paintAtmosphere(effect, phase: phase, color: marks, on: &sprite)
    }

    if !traits.contains(.tailless) {
      var tail = PixelSprite()
      if traits.contains(.bobtail) {
        tail.rows([1...2, 0...3, 0...3, 1...2], x: 16, y: 13 - floating, color: base)
        tail.rect(x: 17, y: 13 - floating, width: 2, height: 1, color: lighter)
      } else {
        let wag = phase == 1 ? -1 : 0
        let tailX = traits.contains(.slender) ? 19 : 18
        let tip = traits.contains(.fluffy) ? 3 : 2
        tail.rect(x: tailX + wag, y: 8 - floating, width: tip, height: 3, color: lighter)
        tail.rect(x: tailX + 1, y: 10 - floating, width: tip, height: 6, color: base)
        tail.rect(x: tailX, y: 14 - floating, width: tip + 1, height: 3, color: shade)
        tail.rect(x: 16, y: 16 - floating, width: tailX - 14, height: 3, color: base)
        if coat.pattern == .point || coat.pattern == .gloves || coat.pattern == .van {
          tail.tint(Rect(x: tailX - 1, y: 6 - floating, width: 5, height: 6), color: marks)
        } else if coat.pattern == .tabby || coat.pattern == .rosettes {
          tail.tint(Rect(x: tailX, y: 12 - floating, width: 4, height: 1), color: marks)
        }
      }
      sprite.stamp(tail, edged: outline)
    }

    var body = PixelSprite()
    let bodyRows: [ClosedRange<Int>] =
      adult
      ? [5...8, 4...9, 3...10, 2...11, 1...12, 0...13, 0...13, 0...13, 1...13, 1...12, 2...12]
      : [3...5, 2...7, 1...8, 0...9, 0...10, 0...10, 1...10, 1...9]
    body.rows(bodyRows, x: adult ? 4 : 5, y: bodyY, color: base)
    if traits.contains(.fluffy) {
      body.rect(x: 5, y: bodyY + 3, width: 5, height: 6, color: base)
      body.set(4, bodyY + 5, base)
      body.set(10, bodyY + 7, lighter)
    }
    if traits.contains(.slender) {
      body.set(17, bodyY + 5, nil)
      body.set(17, bodyY + 8, nil)
    }
    if traits.contains(.curly) {
      body.set(16, bodyY + 3, base)
      body.set(17, bodyY + 4, lighter)
      body.set(18, bodyY + 6, base)
    }
    body.tint(Rect(x: 4, y: bodyY + (adult ? 7 : 5), width: 15, height: 3), color: shade)
    body.tint(Rect(x: 7, y: bodyY + 2, width: 5, height: 5), color: lighter)
    paintBodyMarkings(coat.pattern, on: &body, y: bodyY, marks: marks, light: lighter)
    if kind.fantasy != .ghost {
      let pawY = 20
      let pawWide = traits.contains(.mittenPaws) ? 4 : 3
      let pawColor = coat.pattern == .gloves ? 0xF8EEE3 : lighter
      body.rect(
        x: petted ? 4 : 5, y: pawY - (traits.contains(.shortLegs) || petted ? 0 : 1), width: pawWide,
        height: petted ? 1 : 2, color: pawColor)
      body.rect(x: petted ? 10 : 11, y: pawY, width: pawWide, height: 1, color: pawColor)
    }
    sprite.stamp(body, edged: outline)

    var head = PixelSprite()
    let faceRows: [ClosedRange<Int>] =
      traits.contains(.round)
      ? [2...10, 1...11, 0...12, 0...12, 0...12, 0...12, 1...11, 2...10]
      : [2...10, 1...11, 1...11, 0...12, 0...12, 1...11, 2...10, 3...9]
    head.rows(faceRows, x: headX, y: headY, color: base)
    if traits.contains(.fluffy) {
      head.set(headX - 1, headY + 5, base)
      head.set(headX + 13, headY + 5, base)
    }
    head.tint(Rect(x: headX + 2, y: headY + 1, width: 8, height: 2), color: lighter)
    head.tint(Rect(x: headX, y: headY + 6, width: 14, height: 2), color: shade)
    let innerEar = coat.pattern == .point || coat.pattern == .gloves ? marks : mix(base, with: 0xC67D99, weight: 56)
    paintEars(traits, on: &head, x: headX, y: headY, base: base, inner: innerEar)
    paintFaceMarkings(coat.pattern, on: &head, x: headX, y: headY, marks: marks)
    if traits.contains(.bare) {
      head.rect(x: headX + 4, y: headY + 1, width: 5, height: 1, color: shade)
      head.rect(x: headX + 5, y: headY + 2, width: 3, height: 1, color: shade)
    }
    let blink = phase == 3 || licking
    for offset in [3, 8] {
      let eyeX = headX + offset
      let eyeY = headY + (traits.contains(.flatFace) ? 3 : 4)
      if petted {
        head.set(eyeX - 1, eyeY + 1, outline)
        head.set(eyeX, eyeY, outline)
        head.set(eyeX + 1, eyeY + 1, outline)
      } else {
        head.rect(x: eyeX, y: eyeY, width: 2, height: blink ? 1 : 2, color: outline)
        if !blink {
          head.set(eyeX, eyeY + 1, coat.eyes)
          head.set(eyeX + 1, eyeY, 0xFFF9E7)
        }
      }
    }
    let noseY = headY + (traits.contains(.flatFace) ? 4 : 5)
    head.set(headX + 6, noseY, 0x944C67)
    head.set(headX + 6, noseY + 1, outline)
    head.set(headX + 5, noseY + 1, lighter)
    head.set(headX + 7, noseY + 1, lighter)
    let blush = mix(base, with: 0xE7819E, weight: 55)
    head.set(headX + 2, headY + 6, blush)
    head.set(headX + 10, headY + 6, blush)
    sprite.stamp(head, edged: outline)

    if grooming {
      let reach = noseY + (licking ? 2 : 4)
      var paw = PixelSprite()
      paw.rows([1...2, 0...3, 0...2, 0...1], x: headX + 2, y: reach, color: base)
      paw.rect(x: headX + 3, y: reach, width: 2, height: 2, color: lighter)
      sprite.stamp(paw, edged: outline)
      if licking {
        sprite.set(headX + 6, noseY + 1, 0xDB7296)
        sprite.set(headX + 6, noseY + 2, 0xF3A2BB)
      }
    }
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: headX + 2, y: headY - 3, color: marks) }
    if shiny {
      sprite.sparkle(x: phase == 1 ? 21 : 20, y: 4, color: glint)
      sprite.sparkle(x: 2, y: phase < 2 ? 16 : 15, color: 0xF1AFE5)
    }
    if petted {
      let heartY = 7 - phase * 2
      var heart = PixelSprite()
      heart.set(19, heartY, 0xEA8AAB)
      heart.set(21, heartY, 0xEA8AAB)
      heart.rows([0...4, 1...3, 2...2], x: 18, y: heartY + 1, color: 0xDC779B)
      heart.set(19, heartY + 1, 0xF9C7D4)
      sprite.stamp(heart, edged: 0xA96589)
    }
    return sprite
  }

  private static func renderCarried(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int
  ) -> PixelSprite {
    let traits = kind.traits
    let (base, marks, light, shade) = colors(coat, shiny: shiny)
    let sway = [0, 1, 0, -1][phase]
    let ghost = kind.fantasy == .ghost
    let shoulderY = adult ? 7 : 8
    let hipX = (adult ? 18 : 17) + sway
    let hipY = adult ? 16 : 15
    let shortLegs = traits.contains(.shortLegs)
    let paw = coat.pattern == .gloves ? 0xF8EEE3 : light
    var sprite = PixelSprite()
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }

    var farSide = PixelSprite()
    if traits.contains(.bobtail) {
      farSide.rows([0...1, 0...2, 1...2], x: hipX + 1, y: hipY - 3, color: shade)
    } else if !traits.contains(.tailless) {
      farSide.rect(x: hipX + 1, y: hipY - 3, width: 3, height: 2, color: shade)
      let tip = min(22, hipX + 3)
      farSide.rect(x: tip, y: hipY - 2, width: 2, height: 4, color: base)
      farSide.set(tip, hipY + 2, light)
    }
    if !ghost {
      let farForePawY = shortLegs ? 13 : 15
      farSide.rect(x: 8, y: 10, width: 2, height: farForePawY - 9, color: shade)
      farSide.rect(x: 8, y: farForePawY, width: 2, height: 1, color: paw)
      let farHindPawY = hipY + (shortLegs ? 2 : 4)
      farSide.rect(x: hipX - 3, y: hipY - 1, width: 2, height: farHindPawY - hipY + 2, color: shade)
      farSide.rect(x: hipX - 3, y: farHindPawY, width: 2, height: 1, color: paw)
    }
    sprite.stamp(farSide, edged: outline)

    var torso = PixelSprite()
    let spans: [ClosedRange<Int>] = [
      1...5, 1...6, 2...7, 2...8, 3...9, 3...10, 4...11, 4...12, 5...12, 6...12, 7...11,
    ]
    for (row, span) in spans.prefix(adult ? 11 : 9).enumerated() {
      let bend = row < 3 ? 0 : sway
      torso.rows([span], x: 8 + bend, y: shoulderY + row, color: base)
    }
    torso.tint(Rect(x: 10, y: shoulderY + 2, width: 5, height: 4), color: light)
    torso.tint(Rect(x: 10, y: hipY - 1, width: 12, height: 3), color: shade)
    paintBodyMarkings(coat.pattern, on: &torso, y: shoulderY, marks: marks, light: light)
    if traits.contains(.fluffy) {
      torso.set(19 + sway, hipY - 3, base)
      torso.set(13 + sway, hipY - 2, base)
    }
    sprite.stamp(torso, edged: outline)

    if !ghost {
      var nearLegs = PixelSprite()
      let frontX = 11 + sway
      let frontPawY = shortLegs ? 15 : (adult ? 17 : 16)
      nearLegs.rect(x: frontX - 1, y: 11, width: 3, height: 3, color: base)
      nearLegs.rect(x: frontX, y: 13, width: 2, height: frontPawY - 12, color: base)
      nearLegs.rect(x: frontX, y: frontPawY, width: traits.contains(.mittenPaws) ? 3 : 2, height: 1, color: paw)
      let hindPawY = hipY + (shortLegs ? 3 : 5)
      nearLegs.rect(x: hipX - 1, y: hipY - 1, width: 3, height: 3, color: base)
      nearLegs.rect(x: hipX, y: hipY + 1, width: 2, height: hindPawY - hipY, color: base)
      nearLegs.rect(x: hipX, y: hindPawY, width: 2, height: 1, color: paw)
      sprite.stamp(nearLegs, edged: outline)
    }

    var face = PixelSprite()
    let faceX = 3
    let faceY = 5
    let faceRows: [ClosedRange<Int>] = [2...8, 1...9, 1...10, 0...10, 0...10, 1...9, 2...8, 4...8]
    face.rows(faceRows, x: faceX, y: faceY, color: base)
    face.tint(Rect(x: 5, y: 6, width: 6, height: 2), color: light)
    face.tint(Rect(x: 5, y: 11, width: 9, height: 2), color: shade)
    let inner = mix(base, with: 0xC67D99, weight: 56)
    if traits.contains(.folded) {
      face.rect(x: 4, y: 4, width: 3, height: 2, color: shade)
      face.rect(x: 9, y: 4, width: 4, height: 2, color: base)
      face.set(10, 5, inner)
    } else {
      face.rows([1...1, 0...2, 0...2], x: 4, y: 3, color: shade)
      let tipY = traits.contains(.slender) || traits.contains(.tufted) ? 1 : 2
      face.rows([0...0, 0...1, 0...2, 0...3], x: 9, y: tipY, color: base)
      face.rect(x: 9, y: 4, width: 4, height: 2, color: base)
      face.set(10, 4, inner)
      if traits.contains(.curledEars) { face.set(9, tipY, nil) }
      if traits.contains(.tufted) { face.set(8, tipY, outline) }
    }
    paintFaceMarkings(coat.pattern, on: &face, x: faceX, y: faceY, marks: marks)
    face.set(5, 8, outline)
    face.rect(x: 8, y: 8, width: 2, height: phase == 3 ? 1 : 2, color: outline)
    if phase != 3 { face.set(8, 9, coat.eyes) }
    face.set(3, 9, 0x944C67)
    face.set(4, 10, light)
    face.set(5, 11, light)
    sprite.stamp(face, edged: outline)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: 4, y: 2, color: marks) }
    if shiny { sprite.sparkle(x: 19, y: 5 + phase % 2, color: glint) }
    return sprite
  }

  private static func renderStride(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int, chasing: Bool
  ) -> PixelSprite {
    let (base, marks, lighter, shade) = colors(coat, shiny: shiny)
    let traits = kind.traits
    let airborne = chasing && (phase == 1 || phase == 2)
    let lift = (airborne ? 3 : 0) + (kind.fantasy == .ghost ? 1 : 0)
    let headY = (adult ? 7 : 10) - lift + (phase == 3 ? 1 : 0)
    let bodyY = (adult ? 11 : 13) - lift
    let hip = adult ? 16 : 15
    let pawsY = (traits.contains(.shortLegs) ? 18 : 20) - lift
    var sprite = PixelSprite()
    sprite.rect(x: 3, y: 22, width: 17, height: 1, color: 0xAA97AC)
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }

    var tail = PixelSprite()
    if traits.contains(.bobtail) {
      tail.rows([1...2, 0...3, 0...2], x: hip + 3, y: bodyY, color: base)
    } else if !traits.contains(.tailless) {
      let tipY = bodyY - (airborne ? 3 : 6) + (phase % 2)
      let tipColor = coat.pattern == .point || coat.pattern == .gloves ? marks : lighter
      tail.rect(x: 21, y: tipY, width: 2, height: bodyY - tipY + 1, color: tipColor)
      tail.rect(x: 19, y: bodyY - 1, width: 3, height: 3, color: base)
      tail.rect(x: hip + 2, y: bodyY + 1, width: 4, height: 2, color: shade)
    }
    sprite.stamp(tail, edged: outline)

    if kind.fantasy != .ghost {
      let step = [1, 0, -1, 0][phase]
      var rearLegs = PixelSprite()
      rearLegs.rect(x: 8 - step, y: bodyY + 3, width: 2, height: max(0, pawsY - bodyY - 2), color: shade)
      rearLegs.rect(x: hip - step, y: bodyY + 3, width: 2, height: max(0, pawsY - bodyY - 2), color: shade)
      sprite.stamp(rearLegs, edged: outline)
    }
    var torso = PixelSprite()
    let body: [ClosedRange<Int>] =
      adult ? [2...10, 1...12, 0...12, 0...12, 0...11, 2...11] : [2...9, 1...10, 0...10, 0...10, 2...9]
    torso.rows(body, x: 7, y: bodyY, color: base)
    torso.tint(Rect(x: 7, y: bodyY + 4, width: 13, height: 3), color: shade)
    torso.tint(Rect(x: 9, y: bodyY + 1, width: 6, height: 1), color: lighter)
    if traits.contains(.fluffy) { torso.set(7, bodyY + 4, base) }
    paintBodyMarkings(coat.pattern, on: &torso, y: bodyY, marks: marks, light: lighter)
    if kind.fantasy != .ghost {
      let stride = [1, -1, -2, 0][phase]
      let front = airborne ? 4 : 7 + stride
      let back = airborne ? hip + 3 : hip - stride
      let pawColor = coat.pattern == .gloves ? 0xF8EEE3 : lighter
      torso.rect(x: 7, y: bodyY + 3, width: 3, height: max(0, pawsY - bodyY - 3), color: base)
      torso.rect(x: hip, y: bodyY + 3, width: 3, height: max(0, pawsY - bodyY - 3), color: base)
      torso.rect(x: min(front, 7), y: pawsY - 1, width: abs(front - 7) + 2, height: 1, color: base)
      torso.rect(x: min(back, hip), y: pawsY - 1, width: abs(back - hip) + 2, height: 1, color: base)
      torso.rect(x: front, y: pawsY, width: traits.contains(.mittenPaws) ? 3 : 2, height: 1, color: pawColor)
      torso.rect(x: back, y: pawsY, width: 2, height: 1, color: pawColor)
    }
    sprite.stamp(torso, edged: outline)

    var head = PixelSprite()
    head.rows([2...7, 1...8, 0...8, 0...9, 0...9, 1...8, 3...7], x: 2, y: headY, color: base)
    head.tint(Rect(x: 4, y: headY + 1, width: 6, height: 2), color: lighter)
    let inner = mix(base, with: 0xC67D99, weight: 56)
    if traits.contains(.folded) {
      head.rect(x: 6, y: headY - 1, width: 4, height: 2, color: base)
      head.set(8, headY, inner)
    } else {
      head.rows([0...0, 0...1, 0...2], x: 4, y: headY - 2, color: shade)
      let earY = headY - (traits.contains(.tufted) || traits.contains(.slender) ? 4 : 3)
      head.rows([0...0, 0...1, 0...2], x: 7, y: earY, color: base)
      head.rect(x: 7, y: earY + 2, width: 3, height: headY - earY - 1, color: base)
      head.set(8, headY - 1, inner)
    }
    paintFaceMarkings(coat.pattern, on: &head, x: 1, y: headY, marks: marks)
    head.set(2, headY + 4, 0x944C67)
    head.set(3, headY + 5, lighter)
    head.rect(x: 5, y: headY + 3, width: 2, height: phase == 3 && !chasing ? 1 : 2, color: outline)
    if phase != 3 || chasing { head.set(5, headY + 4, coat.eyes) }
    if traits.contains(.fluffy) { head.set(12, headY + 5, base) }
    sprite.stamp(head, edged: outline)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: 3, y: headY - 4, color: marks) }
    if shiny { sprite.sparkle(x: 20, y: 5 + phase % 2, color: glint) }
    return sprite
  }

  private static func renderRoll(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int
  ) -> PixelSprite {
    let (base, marks, lighter, shade) = colors(coat, shiny: shiny)
    let traits = kind.traits
    let bellyUp = phase == 1 || phase == 2
    var sprite = PixelSprite()
    sprite.rect(x: 4, y: 22, width: 17, height: 1, color: 0xAA97AC)
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }
    var body = PixelSprite()
    let y = adult ? 13 : 15
    body.rows([3...11, 2...13, 1...13, 0...14, 0...14, 1...13, 2...12], x: 6, y: y, color: base)
    body.tint(Rect(x: 9, y: y + 5, width: 12, height: 3), color: shade)
    paintBodyMarkings(coat.pattern, on: &body, y: y - 2, marks: marks, light: lighter)
    if bellyUp {
      body.tint(Rect(x: 10, y: y + 1, width: 7, height: 4), color: lighter)
    }
    if traits.contains(.bobtail) {
      body.rect(x: 20, y: y + 2, width: 2, height: 2, color: marks)
    } else if !traits.contains(.tailless) {
      body.rect(x: 20, y: y + 1, width: 2, height: 4, color: shade)
      body.rect(x: 21, y: y - 1, width: 2, height: 3, color: base)
    }
    if kind.fantasy != .ghost {
      for x in [11, 13, 17, 19] {
        let pawY = bellyUp ? y - (x.isMultiple(of: 3) ? 4 : 3) : y + 1
        body.rect(x: x - phase / 3, y: pawY, width: 2, height: bellyUp ? 4 : 3, color: lighter)
        body.set(x - phase / 3, pawY, 0xC984A1)
      }
    }
    sprite.stamp(body, edged: outline)
    var face = PixelSprite()
    let faceY = y + (bellyUp ? 1 : -1)
    face.rows([2...7, 1...8, 0...8, 0...8, 1...8, 2...7], x: 2, y: faceY, color: base)
    face.tint(Rect(x: 3, y: faceY + 3, width: 7, height: 2), color: lighter)
    if bellyUp {
      face.rows([0...2, 0...1, 0...0], x: 3, y: faceY + 4, color: base)
      face.rows([0...2, 1...2, 2...2], x: 7, y: faceY + 4, color: base)
    } else {
      face.rows([0...0, 0...1, 0...2], x: 3, y: faceY - 2, color: base)
      face.rows([2...2, 1...2, 0...2], x: 7, y: faceY - 2, color: base)
    }
    paintFaceMarkings(coat.pattern, on: &face, x: 0, y: faceY - 2, marks: marks)
    let eyeY = faceY + (bellyUp ? 4 : 2)
    face.rect(x: 4, y: eyeY, width: 2, height: 1, color: outline)
    face.rect(x: 8, y: eyeY, width: 2, height: 1, color: outline)
    face.set(7, eyeY + (bellyUp ? -1 : 1), 0x944C67)
    sprite.stamp(face, edged: outline)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: 2, y: faceY - 4, color: marks) }
    if shiny { sprite.sparkle(x: 17 + phase % 2, y: 7, color: glint) }
    return sprite
  }

  private static func colors(_ coat: CatCoat, shiny: Bool) -> (UInt32, UInt32, UInt32, UInt32) {
    let base = shiny ? mix(coat.color, with: 0xF3CCFF, weight: 35) : coat.color
    let marks = shiny ? mix(coat.markings, with: 0xA48CDE, weight: 32) : coat.markings
    return (base, marks, mix(base, with: 0xFFF3E3, weight: 42), mix(base, with: 0x544967, weight: 30))
  }

  private static func paintMushroomCap(on sprite: inout PixelSprite, x: Int, y: Int, color: UInt32) {
    var cap = PixelSprite()
    cap.rows([2...6, 1...7, 0...8], x: x, y: y, color: color)
    cap.rect(x: x, y: y + 3, width: 9, height: 1, color: 0xEFE0C4)
    cap.set(x + 3, y + 1, glint)
    cap.set(x + 6, y + 2, 0xFCE4D0)
    sprite.stamp(cap, edged: outline)
  }

  private static func paintEars(
    _ traits: CatTraits, on head: inout PixelSprite, x: Int, y: Int, base: UInt32, inner: UInt32
  ) {
    if traits.contains(.folded) {
      head.rect(x: x + 1, y: y - 1, width: 4, height: 2, color: base)
      head.rect(x: x + 8, y: y - 1, width: 4, height: 2, color: base)
      head.set(x + 2, y, inner)
      head.set(x + 10, y, inner)
      return
    }
    let height = traits.contains(.slender) ? 4 : 3
    head.rows([0...0, 0...1, 0...2], x: x + 1, y: y - height, color: base)
    head.rows([2...2, 1...2, 0...2], x: x + 9, y: y - height, color: base)
    head.rect(x: x + 1, y: y - 1, width: 3, height: 2, color: base)
    head.rect(x: x + 9, y: y - 1, width: 3, height: 2, color: base)
    head.rect(x: x + 2, y: y - 1, width: 1, height: 2, color: inner)
    head.rect(x: x + 10, y: y - 1, width: 1, height: 2, color: inner)
    if traits.contains(.tufted) {
      let tuftY = max(0, y - height - 1)
      head.set(x, tuftY, outline)
      head.set(x + 12, tuftY, outline)
    } else if traits.contains(.curledEars) {
      head.set(x, y - height + 1, base)
      head.set(x + 12, y - height + 1, base)
      head.set(x + 1, y - height, nil)
      head.set(x + 11, y - height, nil)
    }
  }

  private static func paintBodyMarkings(
    _ pattern: CatPattern, on body: inout PixelSprite, y: Int, marks: UInt32, light: UInt32
  ) {
    switch pattern {
    case .solid:
      break
    case .tabby:
      for dx in [0, 3, 6] {
        body.tint(Rect(x: 10 + dx, y: y + 3, width: 1, height: 3), color: marks)
        body.tint(Rect(x: 9 + dx, y: y + 5, width: 2, height: 1), color: marks)
      }
    case .waves:
      for (offset, width) in [(3, 5), (6, 4)] {
        body.tint(Rect(x: 9, y: y + offset, width: width, height: 1), color: marks)
        body.tint(Rect(x: 10 + width, y: y + offset - 1, width: 2, height: 1), color: marks)
      }
    case .spots, .rosettes:
      for (spotX, dy) in [(10, 3), (14, 3), (11, 6), (15, 6)] {
        let side = pattern == .spots ? 1 : 2
        body.tint(Rect(x: spotX, y: y + dy, width: side, height: side), color: marks)
        if pattern == .rosettes {
          body.tint(Rect(x: spotX, y: y + dy, width: 1, height: 1), color: light)
        }
      }
    case .ticked, .smoke:
      body.tint(Rect(x: 9, y: y + 4, width: 7, height: 1), color: marks)
      body.tint(Rect(x: 12, y: y + 6, width: 4, height: 1), color: marks)
    case .tuxedo, .gloves:
      body.tint(Rect(x: 5, y: y + 2, width: 5, height: 3), color: 0xF9EEE1)
      body.tint(Rect(x: 6, y: y + 4, width: 3, height: 3), color: 0xF9EEE1)
    case .point:
      body.tint(Rect(x: 4, y: y + 7, width: 6, height: 4), color: marks)
    case .calico, .tortie, .bicolor:
      body.tint(Rect(x: 12, y: y + 2, width: 6, height: 3), color: marks)
      body.tint(Rect(x: 11, y: y + 4, width: 5, height: 2), color: marks)
      let second = pattern == .calico ? 0x665471 : (pattern == .tortie ? light : marks)
      body.tint(Rect(x: 5, y: y + 6, width: 4, height: 3), color: second)
    case .van:
      break
    }
  }

  private static func paintFaceMarkings(
    _ pattern: CatPattern, on head: inout PixelSprite, x: Int, y: Int, marks: UInt32
  ) {
    switch pattern {
    case .ticked, .tabby, .waves:
      head.tint(Rect(x: x + 3, y: y + 2, width: 1, height: 2), color: marks)
      head.tint(Rect(x: x + 6, y: y + 1, width: 1, height: 3), color: marks)
      head.tint(Rect(x: x + 9, y: y + 2, width: 1, height: 2), color: marks)
    case .spots, .rosettes:
      head.set(x + 2, y + 3, marks)
      head.set(x + 9, y + 2, marks)
      head.set(x + 6, y + 2, marks)
    case .point, .gloves:
      head.tint(Rect(x: x + 2, y: y + 3, width: 9, height: 3), color: marks)
      head.tint(Rect(x: x + 4, y: y + 5, width: 5, height: 2), color: marks)
      if pattern == .gloves {
        head.rect(x: x + 6, y: y + 3, width: 1, height: 2, color: 0xF7EADF)
      }
    case .tuxedo:
      head.tint(Rect(x: x + 4, y: y + 5, width: 5, height: 3), color: marks)
      head.set(x + 6, y + 4, marks)
    case .calico, .tortie, .bicolor, .van:
      head.tint(Rect(x: x + 1, y: y - 2, width: 4, height: 6), color: marks)
      head.tint(
        Rect(x: x + 8, y: y - 2, width: 4, height: 4),
        color: pattern == .calico ? 0x665471 : marks)
    case .solid, .smoke:
      break
    }
  }

  private static func paintAtmosphere(
    _ effect: CatFantasy, phase: Int, color: UInt32, on sprite: inout PixelSprite
  ) {
    switch effect {
    case .moon:
      sprite.rows([2...3, 1...2, 0...1, 0...1, 0...2, 1...4, 2...3], x: 17, y: 0, color: glint)
      sprite.set(3, 4, color)
    case .ghost:
      sprite.rect(x: 2, y: 18 - phase / 3, width: 4, height: 1, color: color)
      sprite.rect(x: 16, y: 16, width: 6, height: 1, color: color)
      sprite.rect(x: 19, y: 18, width: 2, height: 1, color: 0xB9B0D4)
      sprite.set(4, 6, color)
    case .cloud:
      sprite.rows([1...3, 0...5, 0...6, 1...5], x: 16, y: 5, color: color)
      sprite.rect(x: 1, y: 15, width: 5, height: 2, color: color)
    case .mushroom:
      sprite.rect(x: 19, y: 19, width: 4, height: 1, color: color)
      sprite.set(20, 20, 0xF4DBB6)
    case .ember:
      sprite.rows([2...2, 2...3, 1...3, 0...4, 0...3, 1...2], x: 18, y: 3 - phase / 2, color: color)
      sprite.set(20, 8 - phase / 2, glint)
      sprite.set(17, 3, color)
    case .frost:
      sprite.sparkle(x: 19, y: 4, color: color)
      sprite.sparkle(x: 3, y: 15, color: 0x9BD8F5)
      sprite.set(21, 6, 0xDEFAFF)
    case .aurora:
      for i in 0..<8 {
        let y = 4 - i / 3 + (phase == 1 ? 1 : 0)
        sprite.set(14 + i, y, color)
        sprite.set(14 + i, y + 1, 0x9B84D5)
      }
      sprite.set(2, 5, color)
    case .constellation:
      sprite.sparkle(x: 19, y: 4, color: color)
      sprite.set(17, 2, glint)
      sprite.set(22, 7, color)
      sprite.set(2, 12, color)
      sprite.set(2, 17, glint)
    }
  }

  private static func renderBox(phase: Int) -> PixelSprite {
    var sprite = PixelSprite()
    sprite.rect(x: 4, y: 19, width: 16, height: 1, color: 0xA293AA)
    var box = PixelSprite()
    box.rows([3...13, 2...14, 1...15, 0...16, 0...16], x: 3, y: 5, color: 0xF0BA78)
    box.rect(x: 4, y: 10, width: 15, height: 9, color: 0xC88F61)
    box.rect(x: 4, y: 10, width: 11, height: 9, color: 0xE0A36D)
    box.rect(x: 4, y: 9, width: 15, height: 1, color: 0xF5CE8D)
    box.rect(x: 10, y: 6, width: 3, height: 5, color: 0xF6DEAC)
    box.set(10, 11, 0xF6DEAC)
    box.set(12, 11, 0xF6DEAC)
    box.rect(x: 7, y: 14, width: 5, height: 3, color: 0xF8ECCF)
    box.rect(x: 8, y: 15, width: 3, height: 1, color: 0xA37166)
    box.rect(x: 15, y: 16, width: 3, height: 1, color: 0xAD6D58)
    sprite.stamp(box, edged: outline)
    if phase == 1 || phase == 2 {
      sprite.sparkle(x: 19, y: 5, color: glint)
    }
    return sprite
  }

  private static func mix(_ color: UInt32, with other: UInt32, weight: UInt32) -> UInt32 {
    var result: UInt32 = 0
    for shift in [0, 8, 16] {
      let a = (color >> shift) & 0xFF
      let b = (other >> shift) & 0xFF
      result |= ((a * (100 - weight) + b * weight) / 100) << shift
    }
    return result
  }
}

private struct Rect {
  let x: Int
  let y: Int
  let width: Int
  let height: Int
}

private struct PixelSprite {
  private static let side = 24
  private var cells = [UInt32?](repeating: nil, count: side * side)

  private func index(_ x: Int, _ y: Int) -> Int? {
    guard (0..<Self.side).contains(x), (0..<Self.side).contains(y) else { return nil }
    return y * Self.side + x
  }

  mutating func set(_ x: Int, _ y: Int, _ color: UInt32?) {
    guard let position = index(x, y) else { return }
    cells[position] = color
  }

  mutating func rows(_ spans: [ClosedRange<Int>], x: Int, y: Int, color: UInt32) {
    for (i, span) in spans.enumerated() {
      for dx in span { set(x + dx, y + i, color) }
    }
  }

  mutating func rect(x: Int, y: Int, width: Int, height: Int, color: UInt32) {
    for dy in 0..<height {
      for dx in 0..<width { set(x + dx, y + dy, color) }
    }
  }

  mutating func tint(_ rect: Rect, color: UInt32) {
    for y in rect.y..<(rect.y + rect.height) {
      for x in rect.x..<(rect.x + rect.width) {
        if let position = index(x, y), cells[position] != nil {
          cells[position] = color
        }
      }
    }
  }

  mutating func stamp(_ sprite: Self, edged outline: UInt32) {
    let neighbors = [(-1, 0), (1, 0), (0, -1), (0, 1)]
    for (position, pixel) in sprite.cells.enumerated() where pixel != nil {
      let x = position % Self.side
      let y = position / Self.side
      for (dx, dy) in neighbors {
        set(x + dx, y + dy, outline)
      }
    }
    for (position, pixel) in sprite.cells.enumerated() {
      if let pixel { cells[position] = pixel }
    }
  }

  mutating func sparkle(x: Int, y: Int, color: UInt32) {
    rect(x: x - 1, y: y, width: 3, height: 1, color: color)
    rect(x: x, y: y - 1, width: 1, height: 3, color: color)
    set(x, y, 0xFFFDF3)
  }

  @MainActor
  func image(size: CGFloat) -> NSImage {
    let bitmapSize = Self.side * 3
    let logicalSize = NSSize(width: size, height: size)
    var bytes = [UInt8](repeating: 0, count: bitmapSize * bitmapSize * 4)
    for y in 0..<bitmapSize {
      for x in 0..<bitmapSize {
        guard let color = cells[(y / 3) * Self.side + x / 3] else { continue }
        let offset = (y * bitmapSize + x) * 4
        bytes[offset] = UInt8(truncatingIfNeeded: color >> 16)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: color >> 8)
        bytes[offset + 2] = UInt8(truncatingIfNeeded: color)
        bytes[offset + 3] = 255
      }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let cgImage = CGImage(
        width: bitmapSize, height: bitmapSize, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: bitmapSize * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return NSImage(size: logicalSize) }
    return NSImage(cgImage: cgImage, size: logicalSize)
  }
}
