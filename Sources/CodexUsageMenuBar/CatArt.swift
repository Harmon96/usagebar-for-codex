import AppKit

enum CatDesktopPose: String, CaseIterable, Equatable, Sendable {
  case idle, walking, grooming, rolling, chasing, carried, petted, earFlick, stretching, dozing, eating, drinking
}

// Each cell is one pixel of original artwork. Shapes and markings are rendered
// directly from the catalog so every variant is available without a download.
@MainActor
enum CatArt {
  static let carriedGrabPoint = CGPoint(x: 10.5 / 24, y: 5.0 / 24)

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
        case .idle, .grooming, .petted, .earFlick:
          return renderCat(kind, coat: coat, adult: adult, shiny: shiny, phase: phase, pose: style)
        case .stretching, .dozing:
          return renderResting(
            kind, coat: coat, adult: adult, shiny: shiny, phase: phase, stretching: style == .stretching)
        case .eating, .drinking:
          return renderAtBowl(
            kind, coat: coat, adult: adult, shiny: shiny, phase: phase, drinking: style == .drinking)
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
    let top = [6...11, 4...13, 3...14, 2...15, 1...16, 1...16, 0...17, 0...17, 0...17]
    round.rows(top + top.reversed(), x: 3, y: 3, color: 0x7164A0)
    round.rows(
      [7...16, 6...17, 5...17, 4...18, 4...18, 4...18, 4...17, 4...17, 4...16, 5...15, 6...13, 7...11],
      x: 0, y: 4, color: 0x9B8FCD)
    round.rows([8...12, 7...12, 6...11, 6...9], x: 0, y: 5, color: 0xBDB2E6)
    round.rows([15...17, 14...18, 14...18, 13...17, 12...17, 11...16, 10...15, 9...14], x: 0, y: 5, color: 0xF8E8CC)
    round.rows([8...13, 6...11, 5...10, 4...8, 5...6], x: 0, y: 13, color: 0xDECDAB)
    round.rows([9...11, 7...10, 7...8], x: 0, y: 5, color: 0xEDE6FA)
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
    paintFantasyTail(kind.fantasy, x: 17, y: bodyY + 4, phase: phase, on: &sprite)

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
    paintFantasyFlank(kind.fantasy, x: 13, y: bodyY + 4, color: marks, on: &body)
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
    let earFlick = pose == .earFlick ? [0, 2, 1, 0][phase] : 0
    paintEars(traits, on: &head, x: headX, y: headY, base: base, inner: innerEar, flick: earFlick)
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
    paintFantasyHead(kind.fantasy, x: headX + 6, y: headY + 1, phase: phase, on: &sprite)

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

  private static func renderResting(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int, stretching: Bool
  ) -> PixelSprite {
    let traits = kind.traits
    let (base, marks, light, shade) = colors(coat, shiny: shiny)
    let floating = kind.fantasy == .ghost ? 2 : 0
    let reach = stretching ? [0, 2, 3, 1][phase] : 0
    let breath = !stretching && (phase == 1 || phase == 2) ? 1 : 0
    let backY = (adult ? 11 : 13) - floating - breath
    let chestY = (stretching && adult ? 15 : 16) - floating
    var sprite = PixelSprite()
    sprite.rect(x: 3, y: 22, width: 18, height: 1, color: 0xAA97AC)
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }
    paintFantasyTail(kind.fantasy, x: 17, y: chestY, phase: phase, on: &sprite)

    var body = PixelSprite()
    body.rows(
      adult ? [6...10, 4...11, 2...12, 0...12, 0...12, 0...12, 0...12] : [4...8, 2...9, 0...10, 0...10, 0...10],
      x: adult ? 7 : 8, y: backY, color: base)
    body.rows([2...9, 0...10, 0...11, 0...11, 1...10], x: 6, y: chestY, color: base)
    body.tint(Rect(x: 7, y: chestY + 3, width: 13, height: 3), color: shade)
    body.tint(Rect(x: 8, y: chestY - 1, width: 5, height: 3), color: light)
    paintBodyMarkings(coat.pattern, on: &body, y: backY, marks: marks, light: light)
    if traits.contains(.fluffy) {
      body.set(19, chestY + 1, base)
      body.set(20, chestY + 2, light)
    }
    if traits.contains(.bobtail) {
      body.rect(x: 18, y: backY + 2, width: 3, height: 2, color: marks)
    } else if !traits.contains(.tailless) {
      let curlY = stretching ? chestY - reach : chestY + 2
      body.rect(x: 19, y: curlY, width: 2, height: chestY + 4 - curlY, color: shade)
      body.rect(x: stretching ? 20 : 16, y: curlY, width: 3, height: 2, color: marks)
    }

    if stretching && floating == 0 {
      let pawY = traits.contains(.shortLegs) ? 19 : 20
      let pawColor = coat.pattern == .gloves ? 0xF8EEE3 : light
      body.rect(x: 5 - reach, y: pawY - 1, width: 4 + reach, height: 2, color: shade)
      body.rect(x: 4 - reach, y: pawY, width: 3 + reach, height: 2, color: pawColor)
      body.rect(x: 15, y: pawY, width: 4, height: 2, color: light)
    }
    paintFantasyFlank(kind.fantasy, x: 15, y: chestY, color: marks, on: &body)
    sprite.stamp(body, edged: outline)

    var face = PixelSprite()
    let faceX = 4 - reach / 2
    let faceY = stretching ? (adult ? 8 : 10) + reach - floating : (adult ? 11 : 13) - breath - floating
    face.rows(
      traits.contains(.round)
        ? [2...10, 1...11, 0...12, 0...12, 0...12, 1...11, 2...10]
        : [3...9, 2...10, 1...11, 0...12, 1...11, 2...10, 3...9],
      x: faceX, y: faceY, color: base)
    face.tint(Rect(x: faceX + 2, y: faceY + 1, width: 8, height: 2), color: light)
    let innerEar = coat.pattern == .point || coat.pattern == .gloves ? marks : mix(base, with: 0xC67D99, weight: 56)
    paintEars(traits, on: &face, x: faceX, y: faceY, base: base, inner: innerEar)
    paintFaceMarkings(coat.pattern, on: &face, x: faceX, y: faceY, marks: marks)
    let eyeY = faceY + (traits.contains(.flatFace) ? 3 : 4)
    for eyeX in [faceX + 3, faceX + 8] {
      face.rect(x: eyeX, y: eyeY, width: 2, height: 1, color: outline)
      face.set(eyeX + 1, eyeY + 1, stretching && reach == 0 ? coat.eyes : shade)
    }
    face.set(faceX + 6, eyeY + 1, 0x944C67)
    sprite.stamp(face, edged: outline)
    paintFantasyHead(kind.fantasy, x: faceX + 6, y: faceY + 1, phase: phase, on: &sprite)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: faceX + 2, y: faceY - 3, color: marks) }
    if shiny { sprite.sparkle(x: 20, y: 6 + phase % 2, color: glint) }
    return sprite
  }

  private static func renderAtBowl(
    _ kind: CatKind, coat: CatCoat, adult: Bool, shiny: Bool, phase: Int, drinking: Bool
  ) -> PixelSprite {
    let traits = kind.traits
    let (base, marks, light, shade) = colors(coat, shiny: shiny)
    let floating = kind.fantasy == .ghost ? 1 : 0
    let backY = (adult ? 11 : 13) - floating
    var sprite = PixelSprite()
    sprite.rect(x: 3, y: 22, width: 18, height: 1, color: 0xAA97AC)
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }
    paintFantasyTail(kind.fantasy, x: 17, y: backY + 4, phase: phase, on: &sprite)

    var body = PixelSprite()
    let back: [ClosedRange<Int>] =
      adult ? [4...9, 2...11, 1...12, 0...12, 0...12, 1...12, 2...11] : [3...7, 1...9, 0...10, 0...10, 1...9]
    body.rows(back, x: 8, y: backY, color: base)
    body.rows([1...8, 0...9, 0...10, 1...10, 2...9], x: 8, y: 16 - floating, color: base)
    body.tint(Rect(x: 9, y: 18 - floating, width: 13, height: 3), color: shade)
    body.tint(Rect(x: 10, y: 14 - floating, width: 7, height: 3), color: light)
    paintBodyMarkings(coat.pattern, on: &body, y: backY, marks: marks, light: light)
    if traits.contains(.fluffy) { body.set(20, 16 - floating, base) }
    if traits.contains(.bobtail) {
      body.rect(x: 20, y: 16 - floating, width: 2, height: 2, color: marks)
    } else if !traits.contains(.tailless) {
      body.rows([2...3, 2...4, 1...4, 0...3, 0...2], x: 18, y: 16 - floating, color: shade)
      body.set(22, 17 - floating, light)
    }
    if floating == 0 {
      let paw = coat.pattern == .gloves ? 0xF8EEE3 : light
      let pawY = traits.contains(.shortLegs) ? 20 : 21
      body.rect(x: 9, y: pawY, width: traits.contains(.mittenPaws) ? 4 : 3, height: 1, color: paw)
      body.rect(x: 15, y: pawY, width: 3, height: 1, color: paw)
    }
    paintFantasyFlank(kind.fantasy, x: 15, y: backY + 4, color: marks, on: &body)
    sprite.stamp(body, edged: outline)

    let dip = (drinking ? [0, 2, 3, 2] : [0, 3, 2, 1])[phase]
    let faceX = 5 - dip / 2
    let faceY = 10 + dip - floating
    let mouthY = faceY + 5
    var face = PixelSprite()
    face.rows([2...8, 1...9, 0...10, 0...10, 0...9, 1...8, 3...6], x: faceX, y: faceY, color: base)
    face.tint(Rect(x: faceX, y: faceY + 4, width: 5, height: 3), color: light)
    let inner = coat.pattern == .point || coat.pattern == .gloves ? marks : mix(base, with: 0xC67D99, weight: 56)
    paintEars(traits, on: &face, x: faceX - 1, y: faceY, base: base, inner: inner)
    paintFaceMarkings(coat.pattern, on: &face, x: faceX, y: faceY, marks: marks)
    face.rect(x: faceX + 4, y: faceY + 3, width: 2, height: 1, color: outline)
    if phase == 0 { face.set(faceX + 4, faceY + 4, coat.eyes) }
    face.set(faceX, faceY + 4, 0x944C67)
    face.set(faceX + 1, mouthY, outline)
    if !drinking, phase == 1 { face.set(faceX + 1, faceY + 6, 0xD57799) }
    sprite.stamp(face, edged: outline)
    paintFantasyHead(kind.fantasy, x: faceX + 5, y: faceY + 1, phase: phase, on: &sprite)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: faceX, y: faceY - 3, color: marks) }
    if shiny { sprite.sparkle(x: 20, y: 7, color: glint) }

    var bowl = PixelSprite()
    bowl.rows([1...7, 0...8, 1...7, 2...6], x: 0, y: 19, color: drinking ? 0x5578B7 : 0x488F91)
    if drinking {
      bowl.rect(x: 2, y: 18, width: 5, height: 1, color: 0x75A8CB)
      bowl.rect(x: 1, y: 19, width: 7, height: 1, color: 0x8DD3F1)
      bowl.rect(x: 2, y: 20, width: 5, height: 1, color: 0xA4BFE8)
      bowl.rect(x: 2, y: 19, width: phase == 3 ? 4 : 2, height: 1, color: 0xDCF5FF)
    } else {
      bowl.rect(x: 1, y: 19, width: 7, height: 1, color: 0xA7D8C8)
      bowl.rect(x: 2, y: 21, width: 5, height: 1, color: 0x6AB2A8)
      bowl.rect(x: 2, y: 18, width: 5, height: 1, color: 0xAF6C47)
      bowl.set(3, 18, 0xE4A768)
      bowl.set(6, 18, 0xD18F54)
    }
    sprite.stamp(bowl, edged: outline)
    if drinking, phase == 2 {
      sprite.rect(x: faceX + 1, y: mouthY, width: 1, height: 19 - mouthY, color: 0xD57799)
      sprite.set(faceX, 19, 0xF3A7BB)
    }
    if drinking, phase == 3 { sprite.set(3, 17, 0x90D9FA) }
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
    paintFantasyTail(kind.fantasy, x: hipX - 1, y: hipY - 1, phase: phase, on: &sprite)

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
    paintFantasyFlank(kind.fantasy, x: hipX - 2, y: hipY - 2, color: marks, on: &torso)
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
    paintFantasyHead(kind.fantasy, x: faceX + 6, y: faceY + 1, phase: phase, on: &sprite)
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
    paintFantasyTail(kind.fantasy, x: hip + 1, y: bodyY + 2, phase: phase, on: &sprite)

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
    paintFantasyFlank(kind.fantasy, x: hip - 1, y: bodyY + 1, color: marks, on: &torso)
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
    paintFantasyHead(kind.fantasy, x: 7, y: headY + 1, phase: phase, on: &sprite)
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
    let shadowY = 22
    let floating = kind.fantasy == .ghost ? 2 : 0
    let backY = shadowY - 2 - floating
    var sprite = PixelSprite()
    sprite.rect(x: 4, y: shadowY - 1, width: 17, height: 1, color: 0x9A879F)
    sprite.rect(x: 5, y: shadowY, width: 15, height: 1, color: 0xBAAABF)
    if let effect = kind.fantasy { paintAtmosphere(effect, phase: phase, color: marks, on: &sprite) }
    var body = PixelSprite()
    let back: [ClosedRange<Int>] = [3...11, 2...13, 1...13, 0...14, 0...14, 1...13, 2...12]
    let backRows = adult ? back : Array(back.dropFirst())
    let y = backY - backRows.count + 1
    paintFantasyTail(kind.fantasy, x: 17, y: y + 1, phase: phase, on: &sprite)
    body.rows(backRows, x: 6, y: y, color: base)
    body.tint(Rect(x: 9, y: backY - 1, width: 12, height: 2), color: shade)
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
    paintFantasyFlank(kind.fantasy, x: 15, y: y + 2, color: marks, on: &body)
    sprite.stamp(body, edged: outline)
    var face = PixelSprite()
    let faceY = bellyUp ? backY - 5 : y - 1
    face.rows([2...7, 1...8, 0...8, 0...8, 1...8, 2...7], x: 2, y: faceY, color: base)
    face.tint(Rect(x: 3, y: faceY + 3, width: 7, height: 2), color: lighter)
    if bellyUp {
      face.rows([0...2, 0...1], x: 3, y: faceY + 4, color: base)
      face.rows([0...2, 1...2], x: 7, y: faceY + 4, color: base)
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
    paintFantasyHead(kind.fantasy, x: 7, y: faceY + 1, phase: phase, on: &sprite)
    if kind.fantasy == .mushroom { paintMushroomCap(on: &sprite, x: 2, y: faceY - 4, color: marks) }
    if shiny { sprite.sparkle(x: 17 + phase % 2, y: 7, color: glint) }
    return sprite
  }

  private static func colors(_ coat: CatCoat, shiny: Bool) -> (UInt32, UInt32, UInt32, UInt32) {
    let base = shiny ? mix(coat.color, with: 0xF3CCFF, weight: 35) : coat.color
    let marks = shiny ? mix(coat.markings, with: 0xA48CDE, weight: 32) : coat.markings
    return (base, marks, mix(base, with: 0xFFF3E3, weight: 42), mix(base, with: 0x544967, weight: 30))
  }

  private static func paintFantasyTail(
    _ effect: CatFantasy?, x: Int, y: Int, phase: Int, on sprite: inout PixelSprite
  ) {
    var tail = PixelSprite()
    switch effect {
    case .clockwork:
      let keyY = y - 7 + phase % 2
      tail.rows([1...4, 0...5, 0...5, 1...4], x: x, y: keyY, color: 0xD98F49)
      tail.rect(x: x + 2, y: keyY + 3, width: 2, height: y - keyY - 1, color: 0xC6794E)
      tail.rect(x: x - 1, y: y - 1, width: 5, height: 2, color: 0xD79D58)
      tail.set(x + 1, keyY + 1, outline)
      tail.set(x + 4, keyY + 1, outline)
      tail.set(x + 2, keyY, 0xFFD792)
      tail.set(x + 3, keyY + 3, 0xFFE4AA)
    case .angler:
      let finY = y - 4 + phase % 2
      tail.rows(
        [4...4, 3...4, 2...4, 1...3, 0...3, 1...3, 2...4, 3...4, 4...4],
        x: x, y: finY, color: 0x43858D)
      tail.rect(x: x - 1, y: y - 1, width: 4, height: 2, color: 0x326571)
      tail.set(x + 3, finY + 3, 0x8FDCC4)
      tail.set(x + 3, finY + 5, 0x8FDCC4)
      tail.set(x + 4, finY + 1, 0x65C6B9)
      tail.set(x + 4, finY + 7, 0x65C6B9)
    case .origami:
      let foldY = y - 6 + phase % 2
      tail.rows(
        [5...5, 4...5, 3...5, 3...4, 2...4, 1...4, 0...3, 0...2],
        x: x, y: foldY, color: 0xB6A6CC)
      tail.rows([3...4, 2...3, 1...2, 0...1], x: x, y: foldY + 3, color: 0xF1E4D8)
      tail.set(x + 5, foldY + 1, 0xD8CDE4)
      tail.set(x + 4, foldY + 4, 0x9684B0)
    default:
      return
    }
    sprite.stamp(tail, edged: outline)
  }

  private static func paintFantasyFlank(
    _ effect: CatFantasy?, x: Int, y: Int, color: UInt32, on body: inout PixelSprite
  ) {
    switch effect {
    case .clockwork:
      body.tint(Rect(x: x - 2, y: y + 1, width: 5, height: 1), color: 0x955A53)
      body.tint(Rect(x: x + 2, y: y + 1, width: 1, height: 3), color: 0x955A53)
      body.tint(Rect(x: x, y: y + 2, width: 1, height: 1), color: 0xFFE4AA)
    case .angler:
      body.tint(Rect(x: x - 1, y: y + 1, width: 1, height: 2), color: color)
      body.tint(Rect(x: x + 1, y: y + 2, width: 1, height: 2), color: 0x74BDB5)
    case .origami:
      for offset in 0..<4 {
        body.tint(Rect(x: x - offset, y: y + offset, width: 1 + 2 * offset, height: 1), color: 0xB6A6CC)
        body.tint(Rect(x: x - offset, y: y + offset, width: 1 + offset, height: 1), color: 0xE6D9ED)
      }
    default:
      break
    }
  }

  private static func paintFantasyHead(
    _ effect: CatFantasy?, x: Int, y: Int, phase: Int, on sprite: inout PixelSprite
  ) {
    switch effect {
    case .clockwork:
      sprite.tint(Rect(x: x - 2, y: y, width: 5, height: 1), color: 0x9E6656)
      sprite.tint(Rect(x: x - 1, y: y, width: 1, height: 1), color: 0xFFD792)
      sprite.tint(Rect(x: x + 1, y: y, width: 1, height: 1), color: 0xFFE4AA)
    case .angler:
      let glowY = max(1, y - 3 + phase / 2)
      var lure = PixelSprite()
      lure.rect(x: x, y: glowY, width: 1, height: y - glowY + 2, color: 0x69AFA3)
      lure.rect(x: x - 3, y: glowY - 1, width: 3, height: 1, color: 0x69AFA3)
      lure.rect(x: x - 4, y: glowY, width: 1, height: 2, color: 0xA4EBC3)
      lure.rect(x: x - 5, y: glowY + 2, width: 2, height: 2, color: phase == 2 ? 0xA3FFD3 : 0xCEFBC0)
      lure.set(x - 4, glowY + 2, 0xF3FFDD)
      sprite.stamp(lure, edged: 0x284E59)
    case .origami:
      for offset in 0..<3 {
        sprite.tint(Rect(x: x + offset - 1, y: y + offset, width: 2, height: 1), color: 0xC4B4D9)
      }
    default:
      break
    }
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
    _ traits: CatTraits, on head: inout PixelSprite, x: Int, y: Int, base: UInt32, inner: UInt32,
    flick: Int = 0
  ) {
    if traits.contains(.folded) {
      head.rect(x: x + 1 - flick, y: y - 1, width: 4 + flick, height: 2, color: base)
      head.rect(x: x + 8, y: y - 1, width: 4, height: 2, color: base)
      head.set(x + 2 - flick, y, inner)
      head.set(x + 10, y, inner)
      return
    }
    let height = traits.contains(.slender) ? 4 : 3
    head.set(x + 1 - flick, y - height, base)
    head.rows([0...1, 0...2], x: x + 1 - flick / 2, y: y - height + 1, color: base)
    head.rows([2...2, 1...2, 0...2], x: x + 9, y: y - height, color: base)
    head.rect(x: x + 1, y: y - 1, width: 3, height: 2, color: base)
    head.rect(x: x + 9, y: y - 1, width: 3, height: 2, color: base)
    head.rect(x: x + 2, y: y - 1, width: 1, height: 2, color: inner)
    head.rect(x: x + 10, y: y - 1, width: 1, height: 2, color: inner)
    if traits.contains(.tufted) {
      let tuftY = max(0, y - height - 1)
      head.set(x - flick, tuftY, outline)
      head.set(x + 12, tuftY, outline)
    } else if traits.contains(.curledEars) {
      head.set(x - flick, y - height + 1, base)
      head.set(x + 12, y - height + 1, base)
      head.set(x + 1 - flick, y - height, nil)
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
    case .clockwork, .angler, .origami:
      break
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
