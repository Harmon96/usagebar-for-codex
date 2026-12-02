import AppKit
import Testing

@testable import CodexUsageMenuBar

@MainActor
struct CatInteractionArtworkTests {
  @Test func everyDesktopPoseHasDistinctVisibleArtworkAndLoopsAfterFourFrames() throws {
    let kind = try #require(CatCatalog.kind("home-mackerel"))
    let artifacts = ProcessInfo.processInfo.environment["USAGEBAR_TEST_ARTIFACTS"].map {
      URL(fileURLWithPath: $0, isDirectory: true)
    }
    if let artifacts { try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true) }

    var seen = Set<Data>()
    for pose in CatDesktopPose.allCases {
      let image = CatArt.image(kind: kind, coat: 0, adult: false, shiny: false, frame: 1, size: 96, pose: pose)
      let nextCycle = CatArt.image(kind: kind, coat: 0, adult: false, shiny: false, frame: 5, size: 96, pose: pose)
      let bitmap = try raster(image)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      let next = try raster(nextCycle)
      #expect(next.representation(using: .png, properties: [:]) == png, "Animation loop for \(pose.rawValue)")
      let distinct = seen.insert(png).inserted
      #expect(distinct, "Distinct artwork for \(pose.rawValue)")

      var hasInk = false
      var hasBackground = false
      for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
          let alpha = try #require(bitmap.colorAt(x: x, y: y)?.alphaComponent)
          hasInk = hasInk || alpha > 0
          hasBackground = hasBackground || alpha == 0
          if hasInk && hasBackground { break }
        }
        if hasInk && hasBackground { break }
      }
      #expect(hasInk && hasBackground, "Visible sprite on a transparent background for \(pose.rawValue)")
      if let artifacts { try png.write(to: artifacts.appending(path: "cat-\(pose.rawValue).png")) }
    }
  }

  @Test func changingCoatAgeOrShinyAppearanceChangesTheDisplayedCat() throws {
    let kind = try #require(CatCatalog.kind("home-mackerel"))
    func image(coat: Int = 0, adult: Bool = false, shiny: Bool = false) throws -> Data {
      let sprite = CatArt.image(kind: kind, coat: coat, adult: adult, shiny: shiny)
      let bitmap = try raster(sprite)
      return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    let kitten = try image()
    let otherCoat = try image(coat: 1)
    let adult = try image(adult: true)
    let shiny = try image(shiny: true)
    #expect(Set([kitten, otherCoat, adult, shiny]).count == 4)
    let firstCoat = try image(coat: -1)
    let lastCoat = try image(coat: Int.max)
    #expect(firstCoat == kitten)
    #expect(lastCoat == otherCoat)
  }

  private func raster(_ image: NSImage) throws -> NSBitmapImageRep {
    let pixels = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    return NSBitmapImageRep(cgImage: pixels)
  }
}
