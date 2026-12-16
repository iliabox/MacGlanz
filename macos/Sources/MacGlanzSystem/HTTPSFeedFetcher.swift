// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Fetches an update feed over HTTPS only: no cookies or cache, a short timeout and a size limit.
/// Used only when the person presses Check for Updates (owner decision 5A); tests use fakes.
public struct HTTPSFeedFetcher: FeedFetching {
    public struct Refused: Error {}

    static let timeout: TimeInterval = 15
    static let maximumSize = 5 * 1_048_576

    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.timeout
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    public func data(from url: URL) async throws -> Data {
        guard url.scheme?.lowercased() == "https" else { throw Refused() }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme?.lowercased() == "https", data.count <= Self.maximumSize
        else { throw Refused() }
        return data
    }
}
