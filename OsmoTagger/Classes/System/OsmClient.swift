import AuthenticationServices
import UIKit
import XMLCoder

struct OSMError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class OsmClient: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let client = OsmClient()
    private let settings = AppSettings.settings
    private var session: ASWebAuthenticationSession?
    private var continuation: CheckedContinuation<String, Error>?
    private var state: String?
    private static let redirect = "https://osmotagger.github.io/oauth2/"
    private(set) var isSigningIn = false

    func checkAuth() async throws {
        guard try settings.token == nil else { return }
        guard !isSigningIn else { throw OSMError("Sign-in is already in progress.") }
        guard !settings.clientID.isEmpty else {
            throw OSMError("Set up an OpenStreetMap client ID before signing in.")
        }
        isSigningIn = true
        defer { isSigningIn = false }
        let server = settings.authServer
        let code = try await requestCode()
        guard server == settings.authServer else { throw CancellationError() }
        let token = try await getAccessToken(code: code)
        guard server == settings.authServer else { throw CancellationError() }
        try settings.setToken(token)
    }

    private func requestCode() async throws -> String {
        let identifier = UUID().uuidString
        var components = URLComponents(string: settings.authServer + "/oauth2/authorize")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: settings.clientID),
            URLQueryItem(name: "scope", value: "read_prefs write_api"),
            URLQueryItem(name: "state", value: identifier),
            URLQueryItem(name: "redirect_uri", value: Self.redirect),
            URLQueryItem(name: "response_type", value: "code"),
        ]
        guard let url = components?.url else { throw URLError(.badURL) }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            state = identifier
            let completion: ASWebAuthenticationSession.CompletionHandler = { [weak self] url, error in
                Task { @MainActor in
                    guard let self, self.state == identifier else { return }
                    self.resumeFlow(url: url, error: error)
                }
            }
            let session: ASWebAuthenticationSession
            if #available(iOS 17.4, *) {
                session = ASWebAuthenticationSession(url: url, callback: .https(host: "osmotagger.github.io", path: "/oauth2/"), completionHandler: completion)
            } else {
                // Older systems deliver the universal link to SceneDelegate.
                session = ASWebAuthenticationSession(url: url, callbackURLScheme: "https", completionHandler: completion)
            }
            self.session = session
            session.presentationContextProvider = self
            if !session.start() {
                resumeFlow(url: nil, error: OSMError("Could not start OpenStreetMap sign-in."))
            }
        }
    }

    static func authorizationCode(from url: URL, state: String) throws -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = components?.queryItems ?? []
        guard components?.scheme == "https", components?.host == "osmotagger.github.io",
              components?.path == "/oauth2/", components?.port == nil, components?.user == nil,
              items.filter({ $0.name == "state" }).map(\.value) == [state],
              let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw OSMError("Could not confirm OpenStreetMap sign-in. Please try again.")
        }
        return code
    }

    func resumeFlow(url: URL?, error: Error?) {
        guard let continuation, let state else { return }
        self.continuation = nil
        self.state = nil
        session?.cancel()
        session = nil
        continuation.resume(with: Result {
            if let error { throw error }
            guard let url else { throw URLError(.badServerResponse) }
            return try Self.authorizationCode(from: url, state: state)
        })
    }

    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }

    private func getAccessToken(code: String) async throws -> String {
        guard let url = URL(string: settings.authServer + "/oauth2/token") else { throw URLError(.badURL) }
        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: Self.redirect),
            URLQueryItem(name: "client_secret", value: settings.clientSecret),
            URLQueryItem(name: "client_id", value: settings.clientID),
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw OSMError("OpenStreetMap could not complete sign-in.")
        }
        return try JSONDecoder().decode(AuthSuccess.self, from: data).access_token
    }

    func downloadOSMData(longitudeDisplayMin: Double, latitudeDisplayMin: Double, longitudeDisplayMax: Double, latitudeDisplayMax: Double) async throws -> Data {
        let bounds = "\(longitudeDisplayMin),\(latitudeDisplayMin),\(longitudeDisplayMax),\(latitudeDisplayMax)"
        guard let url = URL(string: "\(settings.server)/api/0.6/map?bbox=\(bounds)") else { throw URLError(.badURL) }
        return try await Self.load(URLRequest(url: url))
    }

    func getUserInfo() async throws -> OSMUserInfo {
        guard let url = URL(string: "\(settings.server)/api/0.6/user/details.json"), let token = try settings.token else {
            throw OSMError("Sign in to OpenStreetMap first.")
        }
        let server = settings.server
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data = try await Self.load(request)
        guard settings.server == server, try settings.token == token else { throw CancellationError() }
        let info = try JSONDecoder().decode(OSMUserInfo.self, from: data)
        settings.userName = info.user.display_name
        return info
    }

    func sendObjects(_ publication: Publication) async throws {
        var changes = try publication.changeset()
        try await checkAuth()
        guard let token = try settings.token else { throw OSMError("Sign in to OpenStreetMap first.") }
        let server = settings.server
        try await Self.upload(&changes, comment: publication.comment) { method, path, body in
            guard let url = URL(string: "\(server)/api/0.6/changeset/\(path)") else { throw URLError(.badURL) }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            return try await Self.load(request)
        }
    }

    private struct Metadata: Encodable {
        struct Changeset: Encodable { let tag: [Tag] }
        let changeset: Changeset
    }

    static func upload(_ changes: inout osmChange, comment: String,
                       request: (String, String, Data?) async throws -> Data) async throws {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let metadata = Metadata(changeset: .init(tag: [
            Tag(k: "created_by", v: "OsmoTagger \(version) (\(build))"),
            Tag(k: "contact:telegram", v: "https://t.me/OsmoTagger_chat"),
            Tag(k: "comment", v: comment),
        ]))
        let body = try XMLEncoder().encode(metadata, withRootKey: "osm")
        let data = try await request("PUT", "create", body)
        guard let id = Int(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), id > 0 else {
            throw OSMError("OpenStreetMap returned an invalid changeset number.")
        }
        changes.setChangesetID(id: id)
        do {
            let xml = try XMLEncoder().encode(changes, withRootKey: "osmChange")
            _ = try await request("POST", "\(id)/upload", xml)
        } catch {
            _ = try? await request("PUT", "\(id)/close", nil)
            throw error
        }
        // The upload is committed. A failed close must never cause a duplicate retry.
        do {
            _ = try await request("PUT", "\(id)/close", nil)
        } catch {
            Log("Could not close changeset \(id) after upload.")
        }
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401, let auth = request.value(forHTTPHeaderField: "Authorization") {
            let settings = AppSettings.settings
            if request.url?.host == URL(string: settings.server)?.host, let token = try settings.token, auth == "Bearer \(token)" {
                try settings.setToken(nil)
            }
            throw OSMError("Your OpenStreetMap session has expired. Sign in again to continue.")
        }
        guard http.statusCode == 200 else {
            let message = String(decoding: data.prefix(500), as: UTF8.self)
            throw OSMError("OpenStreetMap (\(http.statusCode)) \(message)")
        }
        return data
    }
}
