@testable import CinewispCore
import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif
import Testing

private func url(_ address: String) throws -> URL { try #require(URL(string: address)) }

private func makeInvitation(addresses: [String] = ["https://watch.example"], name: String = "Zoë 李 O'Neil") throws -> Invitation {
    Invitation(
        libraryName: "Smith Family 🎬",
        serverID: "server",
        addresses: try addresses.map(url),
        username: name,
        temporaryPassword: "temp-password"
    )
}

/// What the web page's button opens.
private func openingLink(_ invitation: Invitation) throws -> URL {
    let code = try #require(invitation.link?.fragment)
    return try url("easyfin://invite?code=\(code)")
}

struct InvitationTests {
    @Test
    func linksCarryEverythingWhereTheWebsiteNeverSeesIt() throws {
        let invitation = try makeInvitation(addresses: ["http://192.168.1.5:8096", "https://watch.example/media"])
        let link = try #require(invitation.link)
        #expect(link.absoluteString.hasPrefix("https://benbaran.github.io/easyfin/invite.html#"))
        // Only what follows the # stays in the browser.
        #expect(link.query == nil)
        // Messages would end the link at other characters.
        #expect(try #require(link.fragment).range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil)
        #expect(Invitation(opening: try openingLink(invitation)) == invitation)
    }

    @Test
    func addressesThatWorkAnywhereComeFirst() throws {
        let both = try makeInvitation(addresses: ["http://10.0.0.2:8096", "https://watch.example", "http://10.0.0.2:8096"])
        #expect(both.addresses.map(\.absoluteString) == ["https://watch.example", "http://10.0.0.2:8096"])
        #expect(both.worksAnywhere)
        #expect(try !makeInvitation(addresses: ["http://jellyfin.local:8096"]).worksAnywhere)
    }

    @Test
    func incompleteOrStrangeLinksAreRefused() throws {
        let link = try openingLink(makeInvitation()).absoluteString
        for other in [
            String(link.dropLast(20)),
            "easyfin://invite", "easyfin://invite?code=", "easyfin://invite?code=!!!",
            link.replacingOccurrences(of: "easyfin://invite", with: "easyfin://approve"),
            try openingLink(makeInvitation(addresses: [])).absoluteString,
            try openingLink(makeInvitation(addresses: ["file:///etc/passwd"])).absoluteString,
            try openingLink(makeInvitation(addresses: ["javascript:alert(1)"])).absoluteString,
            try openingLink(makeInvitation(name: "")).absoluteString
        ] {
            #expect(Invitation(opening: try url(other)) == nil, "\(other)")
        }
    }

    @Test(arguments: [
        ("http://192.168.1.5:8096", true), ("http://10.1.2.3", true), ("http://172.16.0.1", true), ("http://172.31.9.9", true),
        ("http://100.64.0.1", true), ("http://127.0.0.1:8096", true), ("http://169.254.1.1", true), ("http://nas:8096", true),
        ("http://NAS.local:8096", true), ("http://media.lan", true), ("http://[fe80::1]:8096", true), ("http://[fd12::1]", true),
        ("http://[::1]:8096", true), ("https://watch.example", false), ("https://watch.example/media", false),
        ("http://172.32.0.1", false), ("http://100.128.0.1", false), ("http://203.0.113.9:8096", false),
        ("http://10.example.com", false), ("http://[2001:db8::1]:8096", false)
    ])
    func knowsWhichAddressesOnlyWorkAtHome(address: String, isHomeOnly: Bool) throws {
        #expect(JellyfinURL.isHomeOnly(try url(address)) == isHomeOnly)
#if canImport(JavaScriptCore)
        let page = try InvitationPage()
        #expect(page.call("isHomeOnly", address)?.toBool() == isHomeOnly)
#endif
    }

    @Test
    func namesAreMadeToSuitTheLibrary() {
        #expect(Invitation.accountName(from: "  Sam ") == "Sam")
        #expect(Invitation.accountName(from: "Sam O’Neil") == "Sam O'Neil")
        #expect(Invitation.accountName(from: "Zoë 李_2") == "Zoë 李_2")
        for other in ["", "   ", ".", "..", "Sam/1", "Sam 😀", "a:b"] {
            #expect(Invitation.accountName(from: other) == nil, "\(other)")
        }
    }

    @Test
    func temporaryPasswordsAreLongAndDifferent() {
        let passwords = (0..<200).map { _ in Invitation.makeTemporaryPassword() }
        #expect(Set(passwords).count == passwords.count)
        #expect(passwords.allSatisfy { $0.count == 12 && $0.allSatisfy { !"01ilo".contains($0) } })
    }

    @Test
    func problemsAreExplainedPlainly() {
        let problems: [InvitationError] = [
            .nameTaken, .nameNotAllowed, .alreadyUsed, .noAnswer(worksAnywhere: true), .noAnswer(worksAnywhere: false)
        ]
        #expect(Set(problems.compactMap(\.errorDescription)).count == problems.count)
    }

#if canImport(JavaScriptCore)
    @Test
    func theWebPageReadsWhatTheAppWrites() throws {
        let page = try InvitationPage()
        let invitation = try makeInvitation(addresses: ["http://10.0.0.2:8096", "https://watch.example"])
        let code = try #require(invitation.link?.fragment)
        let read = try #require(page.call("readInvitation", code))
        #expect(read.forProperty("library")?.toString() == invitation.libraryName)
        #expect(read.forProperty("username")?.toString() == invitation.username)
        #expect(read.forProperty("password")?.toString() == invitation.temporaryPassword)
        #expect(read.forProperty("addresses")?.toArray() as? [String] == invitation.addresses.map(\.absoluteString))
        let link = try #require(page.call("openingLink", code)?.toString())
        #expect(Invitation(opening: try url(link)) == invitation)

        for other in ["", String(code.dropLast(20)), "<script>", "e30"] {
            #expect(page.call("readInvitation", other)?.isNull == true, "\(other)")
        }
        let unsafe = try #require(makeInvitation(addresses: ["javascript:alert(1)"]).link?.fragment)
        #expect(page.call("readInvitation", unsafe)?.isNull == true)
    }
#endif

    @Test("The website sends guests to the App Store, and has everything its script looks for")
    func websiteLinksToTheAppStore() throws {
        let docs = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs")
        let page = try String(contentsOf: docs.appending(path: "invite.html"), encoding: .utf8)
        let script = try String(contentsOf: docs.appending(path: "invite.js"), encoding: .utf8)

        #expect(page.contains("href=\"https://apps.apple.com/app/id6851402314\""))
        let identifiers = script.matches(of: /element\("([a-z-]+)"\)/).map { String($0.output.1) }
        #expect(!identifiers.isEmpty)
        for identifier in identifiers {
            #expect(page.contains("id=\"\(identifier)\""), "The page needs \(identifier)")
        }
    }
}

#if canImport(JavaScriptCore)
/// The script of the website's invitation page, without a browser.
private struct InvitationPage {
    private let context: JSContext

    init() throws {
        context = try #require(JSContext())
        let decode: @convention(block) (String) -> String? = { text in
            // Browsers accept base64 without its padding.
            let padding = String(repeating: "=", count: (4 - text.count % 4) % 4)
            guard let data = Data(base64Encoded: text + padding) else {
                JSContext.current().exception = JSValue(newErrorFromMessage: "Invalid", in: JSContext.current())
                return nil
            }
            return String(data: data, encoding: .isoLatin1)
        }
        context.setObject(decode, forKeyedSubscript: "atob" as NSString)
        let script = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs/invite.js")
        context.evaluateScript(try String(contentsOf: script, encoding: .utf8))
        #expect(context.exception == nil)
    }

    func call(_ function: String, _ argument: String) -> JSValue? {
        context.objectForKeyedSubscript(function).call(withArguments: [argument])
    }
}
#endif

/// Behaves like Jellyfin 12.4 with accounts, passwords, and sign-ins.
private final class FakeLibrary: @unchecked Sendable {
    struct Member {
        let id: String
        var password: String
        var hasJoined = false
    }

    private let lock = NSLock()
    private var members: [String: Member] = [:]
    private var signIns: [String: String] = [:]
    private var losesNextAnswer = false

    init(_ members: [String: String]) {
        self.members = members.mapValues { Member(id: UUID().uuidString, password: $0) }
    }

    func member(_ name: String) -> Member? { lock.withLock { members[name] } }
    var signInCount: Int { lock.withLock { signIns.count } }
    func loseAnswerToPasswordChange() { lock.withLock { losesNextAnswer = true } }

    func answer(_ request: URLRequest) throws -> (Int, String) {
        let body = request.bodyData().flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let token = request.value(forHTTPHeaderField: "Authorization")?
            .components(separatedBy: "Token=\"").dropFirst().first?.components(separatedBy: "\"").first
        return try lock.withLock {
            switch (request.httpMethod ?? "GET", request.url?.path ?? "") {
            case ("GET", "/System/Info/Public"):
                return (200, #"{"Id":"server","ServerName":"Smith Family"}"#)
            case ("POST", "/Users/AuthenticateByName"):
                guard let name = body["Username"] as? String, let member = members[name],
                      member.password == body["Pw"] as? String else { return (401, "Error") }
                members[name]?.hasJoined = true
                let token = UUID().uuidString
                signIns[token] = name
                return (200, #"{"AccessToken":"\#(token)","User":{"Id":"\#(member.id)","Name":"\#(name)"}}"#)
            case ("POST", "/Users/Password"):
                guard let token, let name = signIns[token] else { return (401, "Error") }
                guard members[name]?.password == body["CurrentPw"] as? String else { return (403, "Error") }
                members[name]?.password = body["NewPw"] as? String ?? ""
                signIns = signIns.filter { $0.value != name || $0.key == token }
                if losesNextAnswer {
                    losesNextAnswer = false
                    throw URLError(.networkConnectionLost)
                }
                return (204, "")
            case ("POST", "/Sessions/Logout"):
                token.map { signIns[$0] = nil }
                return (204, "")
            default:
                return (404, "")
            }
        }
    }
}

extension JellyfinClientTests {
    private func join(_ invitation: Invitation, password: String, at library: FakeLibrary) async throws -> JellyfinSession {
        URLProtocolStub.handler = { [self] request in
            guard request.url?.host() == "watch.example" else { throw URLError(.cannotConnectToHost) }
            let (status, json) = try library.answer(request)
            return response(to: request, status: status, json: json)
        }
        defer { URLProtocolStub.handler = nil }
        let locator = ServerLocator(urlSession: stubbedURLSession(), nearby: { [] })
        return try await locator.join(invitation, choosing: password, deviceID: "device").session
    }

    @Test
    func joiningReplacesThePasswordInTheLink() async throws {
        let library = FakeLibrary(["Sam": "temp-password"])
        let invitation = try makeInvitation(name: "Sam")
        let session = try await join(invitation, password: "my own password", at: library)
        #expect(session.username == "Sam")
        #expect(session.serverURL == URL(string: "https://watch.example"))
        #expect(library.member("Sam")?.password == "my own password")

        // Whoever opens the link next can't get in.
        await #expect(throws: InvitationError.alreadyUsed) {
            _ = try await join(invitation, password: "somebody else", at: library)
        }
        #expect(library.member("Sam")?.password == "my own password")
        #expect(library.signInCount == 1)
    }

    @Test
    func joiningAgainAfterALostConnectionWorks() async throws {
        let library = FakeLibrary(["Sam": "temp-password"])
        library.loseAnswerToPasswordChange()
        let invitation = try makeInvitation(name: "Sam")
        await #expect(throws: JellyfinClientError.self) {
            _ = try await join(invitation, password: "my own password", at: library)
        }
        #expect(library.signInCount == 0)
        #expect(try await join(invitation, password: "my own password", at: library).username == "Sam")
    }

    @Test
    func joiningSaysWhenTheLibraryIsOutOfReach() async throws {
        let library = FakeLibrary([:])
        for (address, worksAnywhere) in [("https://off.example", true), ("http://192.168.1.5:8096", false)] {
            await #expect(throws: InvitationError.noAnswer(worksAnywhere: worksAnywhere)) {
                _ = try await join(makeInvitation(addresses: [address]), password: "my own password", at: library)
            }
        }
    }

    @Test
    func invitingAddsAnOrdinaryAccount() async throws {
        let bodies = RecordedRequests()
        URLProtocolStub.handler = { [self] request in
            bodies.record(request)
            let json = switch (request.httpMethod ?? "GET", request.url?.path ?? "") {
            case ("GET", "/Users/Me"): #"{"Policy":{"IsAdministrator":true}}"#
            case ("GET", _): #"[{"Id":"1","Name":"Ana","LastLoginDate":"2026-12-26T22:31:50Z"},{"Id":"2","Name":"Kim"}]"#
            case ("POST", "/Users/New"): #"{"Id":"3","Name":"Sam"}"#
            default: ""
            }
            let isRefused = request.url?.path == "/Users/New" && bodies.last?.contains("Refused") == true
            return response(to: request, status: isRefused ? 400 : 200, json: json)
        }
        defer { URLProtocolStub.handler = nil }
        let client = JellyfinClient(session: session(), urlSession: stubbedURLSession())
        #expect(try await client.canInvite())
        #expect(try await client.members().map(\.hasJoined) == [true, false])
        await #expect(throws: InvitationError.nameTaken) { try await client.addMember(named: "ana", password: "x") }
        await #expect(throws: InvitationError.nameNotAllowed) { try await client.addMember(named: "Refused", password: "x") }
        #expect(try await client.addMember(named: "Sam", password: "temp") == LibraryMember(id: "3", name: "Sam", hasJoined: false))
        #expect(bodies.last == #"POST /Users/New {"Name":"Sam","Password":"temp"}"#)
        try await client.resetPassword(ofMember: "3", to: "again")
        #expect(bodies.last == #"POST /Users/Password?userId=3 {"NewPw":"again"}"#)
        try await client.removeMember("3")
        #expect(bodies.last == "DELETE /Users/3")
    }
}

private final class RecordedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String] = []

    var last: String? { lock.withLock { requests.last } }

    func record(_ request: URLRequest) {
        let body = request.bodyData()
            .flatMap { try? JSONSerialization.jsonObject(with: $0) }
            .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
            .flatMap { String(bytes: $0, encoding: .utf8) }
            .map { " \($0)" } ?? ""
        let query = (request.url?.query()).map { $0.isEmpty ? "" : "?\($0)" } ?? ""
        lock.withLock { requests.append("\(request.httpMethod ?? "GET") \(request.url?.path ?? "")\(query)\(body)") }
    }
}
