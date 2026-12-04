import Foundation

final class AIModelDiscoveryService: Sendable {
    /// One session per process, not per editor sheet; cacheless so no response is cached on disk.
    private nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: configuration)
    }()

    func models(
        provider: AIProviderKind, baseURL: URL, apiKey: String, headers: [String: String]
    ) async throws -> [AIModelDiscovery.Model] {
        let query = try AIModelDiscovery.query(
            provider: provider, baseURL: baseURL, apiKey: apiKey,
            appTitle: Bundle.main.appDisplayName, headers: headers)
        let (data, response) = try await Self.session.data(for: query.request)
        try Task.checkCancellation()
        guard let response = response as? HTTPURLResponse else {
            throw AIModelDiscovery.DiscoveryError.unavailable
        }
        switch response.statusCode {
        case 200:
            let models: [AIModelDiscovery.Model]
            do {
                models = try AIModelDiscovery.decode(data, shape: query.responseShape)
            } catch {
                throw AIModelDiscovery.DiscoveryError.malformedResponse
            }
            guard provider == .ollama else { return models }
            return await withOllamaModalities(
                models, baseURL: baseURL, apiKey: apiKey, headers: headers)
        case 401, 403:
            throw AIModelDiscovery.DiscoveryError.rejectedKey
        case 404, 405, 501:
            throw AIModelDiscovery.DiscoveryError.unsupported
        default:
            throw AIModelDiscovery.DiscoveryError.unavailable
        }
    }

    /// A model `/api/show` cannot describe keeps no modalities, so it is listed without images.
    private func withOllamaModalities(
        _ models: [AIModelDiscovery.Model], baseURL: URL, apiKey: String,
        headers: [String: String]
    ) async -> [AIModelDiscovery.Model] {
        await withTaskGroup(of: (Int, [String]?).self) { group in
            for (index, model) in models.enumerated() {
                guard
                    let request = AIModelDiscovery.ollamaShowRequest(
                        baseURL: baseURL, model: model.id, apiKey: apiKey, headers: headers)
                else { continue }
                group.addTask {
                    guard let (data, response) = try? await Self.session.data(for: request),
                        (response as? HTTPURLResponse)?.statusCode == 200
                    else { return (index, nil) }
                    return (index, AIModelDiscovery.ollamaInputModalities(data))
                }
            }
            var enriched = models
            for await (index, modalities) in group {
                enriched[index].inputModalities = modalities
            }
            return enriched
        }
    }
}
