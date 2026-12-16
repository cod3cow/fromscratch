import Foundation

struct ReleaseVersion: Comparable, CustomStringConvertible {
  private let components: [Int]

  init?(_ version: String) {
    let parts = version.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { part -> Int? in
      guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
      return Int(part)
    }
    guard parts.count == 3, numbers.count == 3 else { return nil }
    components = numbers
  }

  var description: String { components.map(String.init).joined(separator: ".") }

  static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.components.lexicographicallyPrecedes(rhs.components)
  }
}

struct UpdateRelease {
  static let website = URL(string: "https://github.com/cod3cow/fromscratch")!
  static let support = website.appendingPathComponent("issues")
  private static let endpoint = URL(string: "https://api.github.com/repos/cod3cow/fromscratch/releases/latest")!

  let version: ReleaseVersion
  let page: URL

  private struct GitHubRelease: Decodable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
  }

  static func latest() async -> Self? {
    var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      let response = response as? HTTPURLResponse else { return nil }
    return decode(data, status: response.statusCode)
  }

  static func decode(_ data: Data, status: Int) -> Self? {
    guard status == 200, let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
      !release.draft, !release.prerelease else { return nil }
    let tag = release.tag_name
    guard let version = ReleaseVersion(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag) else { return nil }
    return Self(version: version, page: website.appendingPathComponent("releases/tag").appendingPathComponent(tag))
  }
}
