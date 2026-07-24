import Foundation

enum QuotaClientError: LocalizedError {
    case missingConfiguration
    case invalidResponse
    case server(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .missingConfiguration:
            "请先在 iPhone 上配置中继地址和令牌"
        case .invalidResponse:
            "中继返回了无法识别的数据"
        case let .server(status, message):
            "中继错误 \(status)：\(message)"
        }
    }
}
struct QuotaClient: Sendable {
    func fetch(configuration: RelayConfiguration) async throws -> QuotaSnapshot {
        guard let baseURL = configuration.normalizedEndpoint else {
            throw QuotaClientError.missingConfiguration
        }

        var request = URLRequest(url: baseURL.appending(path: "v1/quota"))
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        if !configuration.token.isEmpty {
            request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw QuotaClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "未知错误"
            throw QuotaClientError.server(status: http.statusCode, message: body)
        }

        do {
            return try JSONDecoder().decode(QuotaSnapshot.self, from: data)
        } catch {
            throw QuotaClientError.invalidResponse
        }
    }
}
