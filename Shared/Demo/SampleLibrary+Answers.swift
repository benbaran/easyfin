#if DEBUG
import CinewispCore
import Foundation

/// Which part of the sample library answers which request.
extension SampleLibrary {
    typealias Request = SampleServer.Request
    typealias Answer = SampleServer.Answer

    func answer(_ request: Request) async throws -> Answer {
        if let answer = try await signInAnswer(request) { return answer }
        if let answer = try await quickConnectAnswer(request) { return answer }
        // Everything else needs a sign-in that still counts.
        guard !isSessionExpired else { return .refused }
        guard !isGone(for: request) else { throw URLError(.cannotConnectToHost) }
        return try accountAnswer(request)
            ?? listAnswer(request)
            ?? musicAnswer(request)
            ?? titleAnswer(request)
            ?? markingAnswer(request)
            ?? playlistAnswer(request)
            ?? playbackAnswer(request)
            ?? .missing
    }

    // MARK: Signing in

    private func signInAnswer(_ request: Request) async throws -> Answer? {
        switch request.path {
        case ["System", "Info", "Public"]:
            guard isReachable else { throw URLError(.cannotConnectToHost) }
            return .json([
                "Id": server.id, "ServerName": server.name, "Version": server.version ?? "",
                "StartupWizardCompleted": !Self.isTesting("incomplete-setup")
            ])
        case ["Users", "AuthenticateByName"]:
            if isAddingProfile { try await takeTimeIfAsked() }
            guard !Self.isTesting("login-failure") else { return .refused }
            return signedIn(as: request.body["Username"] as? String ?? "")
        case ["Sessions", "Logout"]:
            return .done
        default:
            return nil
        }
    }

    private func quickConnectAnswer(_ request: Request) async throws -> Answer? {
        switch request.path {
        case ["QuickConnect", "Enabled"]:
            return .json(true)
        case ["QuickConnect", "Initiate"]:
            return .json(quickConnect(isApproved: false))
        case ["QuickConnect", "Connect"]:
            // Long enough to see the code.
            try await Task.sleep(for: .seconds(1))
            if isAddingProfile { try await takeTimeIfAsked() }
            return .json(quickConnect(isApproved: true))
        case ["Users", "AuthenticateWithQuickConnect"]:
            return signedIn(as: Self.quickConnectName)
        default:
            return nil
        }
    }

    private func quickConnect(isApproved: Bool) -> [String: Any] {
        ["Authenticated": isApproved, "Code": Self.quickConnectCode, "Secret": "ui-test-secret"]
    }

    private func signedIn(as name: String) -> Answer {
        let session = beginSession(for: name)
        return .json(["AccessToken": session.accessToken, "User": ["Id": session.userID, "Name": session.username]])
    }

    // MARK: Accounts

    private func accountAnswer(_ request: Request) throws -> Answer? {
        switch (request.method, request.path) {
        case (_, ["Users", "Me"]):
            guard let managesLibrary else { return Answer(status: 503) }
            return .json(["Id": Self.userID, "Policy": [
                "IsAdministrator": managesLibrary, "EnableSubtitleManagement": true, "EnableContentDownloading": true
            ]])
        case ("GET", ["Users"]):
            return .json(members.map(Self.description))
        case (_, ["Users", "New"]):
            let name = request.body["Name"] as? String ?? ""
            let member = LibraryMember(id: UUID().uuidString, name: name, hasJoined: false, access: .everything)
            members.append(member)
            return .json(Self.description(of: member))
        case (_, ["Users", "Password"]):
            return request.body["CurrentPw"] as? String == "wrong" ? Answer(status: 403) : .done
        case ("DELETE", let path) where path.count == 2 && path[0] == "Users":
            members.removeAll { $0.id == path[1] }
            return .done
        case (_, ["QuickConnect", "Authorize"]):
            return request.query["code"] == Self.quickConnectCode ? .json(true) : .missing
        case ("POST", ["UserImage"]):
            return .done
        default:
            return memberAnswer(request)
        }
    }

    /// What one person may watch.
    private func memberAnswer(_ request: Request) -> Answer? {
        guard request.path.count > 1, request.path[0] == "Users",
              let index = members.firstIndex(where: { $0.id == request.path[1] }) else { return nil }
        guard request.method == "POST" else { return .json(Self.description(of: members[index])) }
        let some = request.body["EnabledFolders"] as? [String] ?? []
        members[index] = LibraryMember(
            id: members[index].id, name: members[index].name, hasJoined: members[index].hasJoined,
            access: request.body["EnableAllFolders"] as? Bool == true ? .everything : .only(Set(some))
        )
        return .done
    }

    private static func description(of member: LibraryMember) -> [String: Any] {
        var description: [String: Any] = ["Id": member.id, "Name": member.name]
        if case .only(let some) = member.access {
            description["Policy"] = ["EnableAllFolders": false, "EnabledFolders": some.sorted()] as [String: Any]
        } else {
            description["Policy"] = ["EnableAllFolders": true, "EnabledFolders": [String]()] as [String: Any]
        }
        description["LastLoginDate"] = member.hasJoined ? "2026-01-01T12:00:00Z" : nil
        return description
    }

    // MARK: Lists

    private func listAnswer(_ request: Request) throws -> Answer? {
        switch request.path {
        case ["UserViews"], ["Library", "MediaFolders"]:
            return .encoded(everything(try libraries()))
        case ["UserItems", "Resume"]:
            return .encoded(everything(resumeItems))
        case ["Shows", "NextUp"]:
            guard let seriesID = request.query["seriesId"] else { return .encoded(everything(nextUpItems)) }
            return .encoded(everything([episodeToPlay(inSeries: seriesID)].compactMap { $0 }))
        case ["Items", "Latest"]:
            return .encoded(latestItems(inLibrary: request.query["parentId"]))
        case ["Artists"]:
            return .encoded(page(of: artists, for: request))
        case ["Items"]:
            return .encoded(page(of: items(for: request), for: request))
        default:
            return filterAnswer(request)
        }
    }

    private func filterAnswer(_ request: Request) -> Answer? {
        switch request.path {
        case ["Genres"]: names(filterOptions.genres)
        case ["Studios"]: names(filterOptions.studios)
        case ["Years"]: names(filterOptions.years.map(String.init))
        default: nil
        }
    }

    private func names(_ names: [String]) -> Answer {
        .json(["Items": names.map { ["Id": $0, "Name": $0] }, "TotalRecordCount": names.count])
    }

    private func everything(_ items: [JellyfinItem]) -> ItemsResponse {
        ItemsResponse(items: items, totalRecordCount: items.count)
    }

    private func page(of items: [JellyfinItem], for request: Request) -> ItemsResponse {
        page(of: items, startIndex: request.number("startIndex") ?? 0, limit: request.number("limit") ?? items.count)
    }

    private func items(for request: Request) -> [JellyfinItem] {
        let types = request.list("includeItemTypes")
        if types == ["Playlist"] {
            return playlists
        }
        if let term = request.query["searchTerm"] {
            return titles(named: term, types: types)
        }
        if let personID = request.query["personIds"] {
            return titles(withPerson: personID, types: types)
        }
        switch types {
        case ["MusicAlbum"]:
            return albums(byArtist: request.query["artistIds"])
        case ["Audio"]:
            return songs(onAlbum: request.query["parentId"])
        default:
            return filteredItems(parentID: request.query["parentId"], filters: Self.filters(from: request)).filter {
                types.isEmpty || types.contains($0.type ?? "")
            }
        }
    }

    private static func filters(from request: Request) -> LibraryFilters {
        LibraryFilters(
            sort: request.list("sortBy").first.flatMap(LibrarySort.init) ?? .name,
            watch: request.query["isPlayed"].map { $0 == "true" ? .watched : .unwatched } ?? .any,
            favoritesOnly: request.query["isFavorite"] == "true",
            genre: request.query["genres"],
            studio: request.query["studios"],
            year: request.number("years"),
            collectionsOnly: request.list("includeItemTypes") == ["BoxSet"]
        )
    }

    private func musicAnswer(_ request: Request) -> Answer? {
        switch request.path.last {
        case "InstantMix":
            return .encoded(everything(songs(onAlbum: nil)))
        case "Lyrics" where request.path.contains(Self.tracks[0].id):
            return .json(["Lyrics": Self.lyrics.enumerated().map { ["Text": $1, "Start": $0 * 50_000_000] as [String: Any] }])
        default:
            return nil
        }
    }

    // MARK: One title

    private func titleAnswer(_ request: Request) throws -> Answer? {
        guard request.method == "GET", request.path.count >= 2, ["Items", "Shows", "Videos"].contains(request.path[0]) else { return nil }
        let id = request.path[1]
        switch Array(request.path.dropFirst(2)) {
        case []:
            return try item(id: id).map(details)
        case ["AdditionalParts"]:
            return .encoded(everything(id == Self.followingEpisode.id ? [Self.followingEpisodePart] : []))
        case ["Similar"]:
            return .encoded(everything(similarItems(to: id)))
        case ["LocalTrailers"]:
            return .encoded(extras(for: id).filter { $0.type == "Trailer" })
        case ["SpecialFeatures"]:
            return .encoded(extras(for: id).filter { $0.type != "Trailer" })
        case ["Seasons"]:
            return .encoded(everything(seasons(ofSeries: id)))
        case ["Episodes"]:
            let episodes = episodes(ofSeries: id)
            let start = episodes.firstIndex { $0.id == request.query["startItemId"] } ?? 0
            return .encoded(everything(Array(episodes.dropFirst(start).prefix(request.number("limit") ?? episodes.count))))
        case ["Images", "Backdrop"]:
            return Self.scene.map { Answer(data: $0) }
        default:
            return nil
        }
    }

    /// Everything a server knows about a title, whichever part was asked for.
    private func details(of item: JellyfinItem) throws -> Answer {
        var details = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any] ?? [:]
        details["MediaStreams"] = tracks
        details["Chapters"] = Self.chapters.map { ["Name": $0.name, "StartPositionTicks": $0.startTicks] }
        return .json(details)
    }

    // MARK: Watched, favorites, and playlists

    private func markingAnswer(_ request: Request) -> Answer? {
        guard request.path.count >= 2, let item = item(id: request.path[1]) else { return nil }
        let data = item.userData
        switch request.path[0] {
        case "UserPlayedItems":
            return mark(item, position: 0, played: request.method == "POST", favorite: data?.isFavorite)
        case "UserFavoriteItems":
            return mark(item, position: data?.playbackPositionTicks, played: data?.played, favorite: request.method == "POST")
        case "UserItems" where request.method == "GET":
            return .encoded(data ?? UserData(playbackPositionTicks: 0, played: false, playedPercentage: 0))
        case "UserItems":
            return mark(item, position: 0, played: data?.played, favorite: data?.isFavorite)
        default:
            return nil
        }
    }

    private func mark(_ item: JellyfinItem, position: Int64?, played: Bool?, favorite: Bool?) -> Answer {
        let data = UserData(
            playbackPositionTicks: position,
            played: played,
            playedPercentage: position == 0 ? 0 : item.userData?.playedPercentage,
            isFavorite: favorite
        )
        update(data, for: item)
        return .encoded(data)
    }

    private func playlistAnswer(_ request: Request) -> Answer? {
        let path = request.path
        if request.method == "DELETE", path.count == 2, path[0] == "Items" {
            deletePlaylist(path[1])
            return .done
        }
        guard path.first == "Playlists" else { return nil }
        switch (request.method, path.count) {
        case ("POST", 1):
            return .json(["Id": createPlaylist(named: request.body["Name"] as? String ?? "").id])
        case ("POST", 2):
            renamePlaylist(path[1], to: request.body["Name"] as? String ?? "")
        case ("GET", 3):
            return .encoded(everything(playlistItems(path[1])))
        case ("POST", 3):
            add(request.list("ids"), toPlaylist: path[1])
        case ("DELETE", 3):
            remove(request.list("entryIds"), fromPlaylist: path[1])
        case ("POST", 6):
            move(path[3], inPlaylist: path[1], to: Int(path[5]) ?? 0)
        default:
            return nil
        }
        return .done
    }

    // MARK: Playback

    private func playbackAnswer(_ request: Request) -> Answer? {
        let path = request.path
        switch path.first {
        case "Sessions":
            return .done
        case "MediaSegments":
            return .json(["Items": Self.segments.map {
                ["Id": $0.id, "Type": $0.type, "StartTicks": $0.startTicks, "EndTicks": $0.endTicks]
            }])
        case "Items" where path.last == "PlaybackInfo":
            return .json(["PlaySessionId": "demo-session", "MediaSources": [[
                "Id": "demo-source", "Container": "mkv", "SupportsDirectPlay": false, "SupportsDirectStream": true,
                "TranscodingUrl": "/videos/demo/master.m3u8", "DefaultAudioStreamIndex": 1, "DefaultSubtitleStreamIndex": 3,
                "MediaStreams": tracks
            ]]])
        case "Items" where path.dropFirst(2).starts(with: ["RemoteSearch", "Subtitles"]):
            if request.method == "POST" {
                addSubtitles()
                return .done
            }
            return .json([
                ["Id": "exact", "Name": "Sample movie, full version", "IsHashMatch": true],
                ["Id": "sounds", "Name": "Sample movie, with sounds", "HearingImpaired": true]
            ])
        default:
            return nil
        }
    }
}
#endif
