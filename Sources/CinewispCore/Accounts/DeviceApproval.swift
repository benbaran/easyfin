import Foundation

/// Lets someone who's signed in on one device sign in another, by scanning or typing the code it shows.
public enum DeviceApproval {
    public static let codeLength = 6

    /// The link inside the picture that a device shows, for another device's camera.
    public static func link(code: String) -> URL? {
        var components = URLComponents()
        components.scheme = "easyfin"
        components.host = "approve"
        components.queryItems = [URLQueryItem(name: "code", value: code)]
        return components.url
    }

    public static func code(from url: URL) -> String? {
        guard url.scheme == "easyfin", url.host == "approve",
              let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else { return nil }
        let code = digits(in: value)
        return code.count == codeLength ? code : nil
    }

    /// Only the digits someone typed or pasted, without spaces or extra ones.
    public static func digits(in text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(codeLength))
    }
}

/// Why a code couldn't sign in another device.
public enum DeviceApprovalError: Error, Equatable {
    case unknownCode
}

public extension JellyfinClient {
    /// Signs in the device that shows this code, as the person who uses this client.
    func approveDevice(code: String) async throws {
        do {
            let isApproved: Bool = try await approval(code: code)
            guard isApproved else { throw DeviceApprovalError.unknownCode }
        } catch JellyfinClientError.requestFailed(let status) where status == 404 || status == 500 {
            // The server doesn't know the code, or another device already used it.
            throw DeviceApprovalError.unknownCode
        }
    }
}
