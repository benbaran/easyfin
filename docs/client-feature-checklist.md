# Jellyfin Client Feature Checklist

This checklist defines the intended Cinewisp feature roadmap for iPhone, iPad, Apple TV, and Mac. Items marked complete are implemented; all other items are planned.

## Left to check on real devices

No simulator can show these.

- [ ] Check the waiting messages on a physical iPhone and Apple TV with a slow server, a phone call, and Wi-Fi turned off during a video.
- [ ] Check the words in the small window on a physical iPhone, iPad, and Apple TV, also while the app is in the background. Simulators have no small window.
- [ ] Check on a real TV which speeds it follows, and hide the choice where it does nothing.
- [ ] Verify the new player with AirPlay, HDR video, and Picture-in-Picture on physical devices.
- [ ] Verify the Apple TV playback bar with a Siri Remote on a physical Apple TV.
- [ ] Verify staying signed in across app and system updates, and switching between Wi-Fi and cellular, on physical devices.
- [ ] Check the partly folded position on a real iPhone Duo. The simulator can't fold for automated checks.
- [ ] Scan the Apple TV's picture with a physical iPhone's camera.
- [ ] Verify AV1, HDR, and Dolby Vision on physical devices, including one without an AV1 decoder and one without HDR.
- [ ] Ask Siri for a title, and open one from Spotlight, on a physical iPhone and Apple TV.
- [ ] Verify the widget on a physical iPhone and iPad.
- [ ] Listen to the app with VoiceOver on a physical iPhone, Apple TV, and Mac, also while a video waits and when the next episode counts down.
- [x] Resume a paused download on a physical iPhone after the screen was locked. It continues from where it stopped (checked January 1, 2027).
- [ ] Check downloads on a physical iPhone, also of a converted video: a locked screen, and moving from Wi-Fi to cellular.
- [ ] Verify the sleep timer on physical devices with the screen locked and while using AirPlay.
- [ ] On physical devices, check that a video with subtitles keeps playing in time when it moves to AirPlay and back, and that surround sound reaches a receiver.
- [ ] Review the resized Apple TV store artwork in App Store Connect and verify home-icon/Top Shelf rendering on a physical Apple TV.
- [ ] Confirm the trial and the purchase with the App Store version.

## Phase 0: Current baseline

- [x] Configure a Jellyfin server URL.
- [x] Discover Jellyfin servers automatically whenever the connection screen opens through UDP 7359, with a bounded HTTP 8096 fallback and manual entry available during the search.
- [x] Find a server that names an address this device can't reach, such as one inside a container, at the address its reply came from. The app checks that the same server answers there.
- [ ] Turn on the multicast entitlement when Apple approves it (requested December 26, 2026), and check UDP discovery on a physical iPhone and Apple TV. Until then, real devices only use the HTTP fallback.
- [x] Validate discovered and manually entered server addresses before authentication.
- [x] Remember recently connected server addresses.
- [x] Remember validated discovered servers before sign-in; keep temporarily unavailable servers saved for later retry without automatically connecting to them.
- [x] Sign in with a username and password, or with only a name when the account has no password.
- [x] Try the encrypted address first when someone types a name such as `media.example.com`. The system refuses unencrypted connections beyond the home network, and names such as `nas.lan` count as beyond it.
- [x] Ask for an update when a server is older than Jellyfin 10.9, which doesn't answer several of the app's requests.
- [x] Remember which server a sign-in belongs to, so another home's server at the same address never sees it, and never signs anyone out.
- [x] Sign in with Quick Connect.
- [x] Store the current session securely in Keychain.
- [x] Browse top-level libraries and nested items.
- [x] Search for library media.
- [x] Display item artwork and metadata.
- [x] Start direct playback with AVPlayer.
- [x] Provide native iOS and tvOS targets.

## Phase 1: Reliable playback

- [x] Replace the static `Videos/{id}/stream?Static=true` URL with Jellyfin `PlaybackInfo`.
- [x] Send a device profile that describes supported containers, codecs, audio, and subtitles.
- [x] Select direct play, remux, direct stream, or transcode using the server response.
- [x] Support authenticated HLS playback when a remux or transcode is required.
- [x] Avoid placing access tokens in logs and media URL query parameters where headers are supported.
- [x] Resume playback from Jellyfin's saved position.
- [x] Report playback start, progress, and stop events.
- [x] Show a clear retry/close screen when playback preparation fails.
- [x] Say why a video isn't moving, beside the spinner and in plain words: converting, loading, reconnecting, a library that doesn't answer, or a device that's offline. A wait that takes long says what to expect, and offers Lower Quality for this video when that helps. Demo Mode has no slow videos; launch the app with `-ui-testing -ui-testing-signed-in -ui-testing-slow-video` to see one.
- [x] Open a video that breaks off again at the same moment, and have the server convert it when the file is the problem: unreadable files, damaged or missing parts, sound without a picture, and errors. Only when that doesn't help, say what's wrong, with Try Again, Lower Quality, or Skip Ahead.
- [x] Continue after a phone call, a restart of the server, and a restart of the system's player.
- [x] Leave a slow conversion alone instead of starting it over, and play what has arrived after 20 seconds, which the system otherwise holds back.
- [x] Play a real video over a real connection in the tests, with more than thirty kinds of trouble: refusals, silence, slow or cut-off answers, damaged or missing parts, failed conversions, and restarts.
- [x] Keep pictures and lists from running into the time, the battery, and the Dynamic Island on iPhone and iPad.
- [x] Add audio track selection.
- [x] Add subtitle track selection, including external and embedded subtitles.
- [x] Keep a video playing while someone changes it. The app used to open it again for every choice, so the library started over and the screen blamed a slow connection.
  - [x] Turn subtitles on, off, or to another language. A stream already holds every text subtitle, and the app draws the words over an original file.
  - [x] Show subtitles earlier or later.
  - [x] Change the language of an original file, which already holds them all.
  - [x] Leave the video alone when a choice changes nothing: the same language again, or a quality that sends the same video.
  - [x] Keep a paused video ready for half an hour. Jellyfin threw a converted one away after a minute without news.
  - [x] Say that the video is getting ready when it must open again: for subtitles made of pictures, another language or a smaller picture in a stream, subtitles found for a stream, and a move to a TV.
  - [x] Start an original file in someone's preferred language or with subtitles as it is, instead of asking the library for a stream. The player shows words inside the file by itself, and the app draws those in files of their own. Checked against a real Jellyfin 12.4 server.
  - [x] Show the words that the app draws in the small window too. They become part of the picture while the window is open. A stream shows its own words there, without a changed timing.
- [x] Offer video quality choices: Automatic, Save Data, and Best.
- [x] Add playback-focused unit tests and integration fixtures.

**Exit criteria:** common direct-play, remux, and transcode scenarios play reliably; progress is visible in Jellyfin; and failed playback produces an actionable message.

## Phase 2: Native Apple integration

- [x] Add AirPlay.
  - [x] Say so when a TV refuses a video, instead of converting it for nothing.
  - [x] Leave a video alone that starts on a TV. The app saw no picture on its own screen and converted the video after five seconds.
  - [x] Turn the player into a remote while a TV shows the video: the TV's name, a scene from the video, and only controls that work there. The TV draws the subtitles itself, so their size and timing can't change.
  - [x] Keep a video playing on a TV while someone browses. Closing the player leaves it in the small bar that music uses, and whatever they choose next plays on the TV.
  - [x] AirPlay from a Mac, with the native Mac app. macOS 27.3 refused every video from the iPad app, even Apple's own test stream. Videos play on a Roku TV from the Mac app while its owner browses.
- [x] Add Picture-in-Picture on supported iOS and iPadOS devices.
- [x] Replace the system's iPhone and iPad video controls with Cinewisp's own: play, 10-second skips, a timeline with chapter marks, subtitles, audio, chapters, small window, and fill screen. Controls hide after four seconds of playback, but not while paused or with VoiceOver or Switch Control.
- [x] Try the iPad version on a Mac with Apple silicon. It can't send videos to every TV, so Macs get [their own version](#mac-version-after-102) instead, and the iPad version stays unavailable there.
  - [x] Open the free trial and the playlist picker on a Mac, where both crashed the app.
  - [x] Show the icons in lists in the app's own color. On a Mac they were blue.
- [x] Move Apple TV's chapters, subtitles, audio, speed, video quality, Skip, and Next Episode into the system player's own playback bar, which hides while a video plays. This replaces the buttons that stayed over the video and the "Choose a moment" panel.
- [x] Add Now Playing metadata and lock-screen/Control Center remote commands.
- [x] Integrate Siri Remote media controls and focus behavior.
- [x] Start the highlighted title, or the open title page's, with the remote's Play button. While music plays, the button keeps controlling the music.
- [x] Skip 10 seconds by tapping twice on either side of the picture on iPhone and iPad.
- [x] When a title has several copies, play the best picture that the server doesn't have to convert. Another cut, such as an extended one, only plays when someone picks it.
- [x] Offer those copies on the title page as Best Picture, Smaller, or the cut's own name, and remember the choice wherever the title starts next. Titles with one copy show nothing new.
- [x] Add tvOS Top Shelf Continue Watching and Next Up content with direct playback, or recently added videos when there is nothing to continue.
- [x] Keep music playing in the background, with its controls on the Lock Screen.
- [x] Look at every main screen in the window widths of iPad split view and Stage Manager, from 320 to 981 points. In the narrowest, a title's buttons now take two rows instead of cutting off their names, and Browse keeps two columns.
- [x] Close a video without flashing the loading sign.
- [ ] Offer the app in other languages.
- [x] Review App Transport Security and local-network permission behavior.

**Exit criteria:** controls work consistently through the player UI, Siri Remote, Control Center, AirPlay, and system PiP where supported.

## Phase 3: Complete home and library experience

- [x] Add Continue Watching with progress, remaining time, one-tap resume, and refresh after playback and whenever the app comes back.
  - [x] Ask where someone stopped just before playing, so a place from another device is never lost to an older one.
  - [x] Load Home and clear the widget after every change of profile, including removing one and joining a library.
- [x] Add Next Up with one-tap episode playback and refresh after playback.
- [x] Add Latest and recommended content.
- [x] Open a title's page from every poster, including Recently Added. Only wide pictures with a play symbol play at once.
- [x] List the current season's episodes on the show's page, starting at the next one to watch.
- [x] Add collection and See All discovery rails on Home.
- [x] Add watched/unwatched controls.
- [x] Add favorite controls.
- [x] Add seasons and episodes as first-class navigation.
- [x] Add collections and collection contents.
- [x] Add genre, studio, person, year, and filter browsing. Browse lists genres directly.
- [x] Add similar-item discovery.
- [x] Add library sort, watched/favorite, genre, studio, year, and collection filters.
- [x] Remember filters for each library.
- [x] Sort libraries, load them in pages, and show one kind of loading state.
- [x] Add Quick Connect, especially for tvOS sign-in.
- [x] Add multiple users, servers, and fast profile switching.
- [x] Give every profile a page: its picture and library, Change Picture (iPhone and iPad), Change Password, and Remove This Profile, also for profiles that aren't in use. Addresses stay behind Details.
  - [x] Change a library's address after checking that the same library answers there. Everyone on the device who uses it moves along, and keeps their downloads and searches.
  - [x] Always have Jellyfin check the current password. Without the account's ID in the request, 12.4.0 skips that for people who manage the library; verified against that server.
  - [ ] Change a profile's name. It's also the sign-in name, so check first who may change it.
- [x] Allow profile setup to be cancelled without changing the current profile, including during sign-in.
- [x] Add clear empty, offline, unauthorized, and unavailable states.
- [x] Keep people signed in: confirm a rejected sign-in with the server before ending it, and read saved sign-ins again if the device wasn't unlocked yet when the app started.
- [x] Remember an address for watching away from home and switch by itself. A server whose home address changed is found again nearby. The app never gives up encryption by itself, and never sends a sign-in before the server at the new address identifies itself.

**Exit criteria:** a user can sign in, resume, discover, browse, mark, and search content without leaving the native app.

## Phase 3B: Clear navigation and interface

- [x] Use persistent Home, Browse, My Lists, and Search destinations. Profile is a tab on Apple TV and a button at the top of each main screen on iPhone and iPad.
- [x] Adapt iPhone tabs into an iPad sidebar and verify Browse and Back navigation on iPad and Apple TV with fixtures.
- [x] Start Home with one large picture of the most recent unfinished title and a Resume button, then the rest of Continue Watching, Next Up, Libraries, Recently Added in each library, and Recommended. Very large text shows a normal row instead.
- [x] Fill the Apple TV background with the highlighted title, and dim it behind rows of cards.
- [x] Follow Apple's Apple TV layout guide: 80-point sides, 40 points between cards, card widths that fill a row, and room for a highlighted card to grow without covering words.
- [x] Leave out large titles where the tab bar already names the screen.
- [x] Show search suggestions, search results, a person's titles, and similar titles in as many columns as fit, with Show All for long groups.
- [x] Use black and white for the app's own color, so color comes from the artwork.
- [x] Ask who's watching when the app opens on a device with several profiles. A Top Shelf link skips the question.
- [x] Give Libraries a dedicated Browse destination.
- [x] Give Favorites, Collections, and Playlists a dedicated My Lists destination.
- [x] Show Play, Favorite, Watched, and Add to List as visible labelled item actions.
- [x] Keep playlist creation available from My Lists and the Add to List picker.
- [x] Add titles from inside a playlist with a searchable picker, including whole shows and albums.
- [x] Give every popup one of three forms: a small box to type a name, a centered question with Cancel for anything that can't be undone, and a sheet for choosing or reading. Sheets on iPhone and iPad start at half height; Apple TV uses the whole screen.
- [x] Close the playlist picker by itself after showing a checkmark next to the chosen playlist.
- [x] Show a season as wide pictures with numbered episode names, and albums and artists as covers.
- [x] Use both halves of the screen in the music player on Apple TV and iPad: the song on one side, Up Next on the other.
- [x] Group Profile into Profiles, Watching, Help, and Account.
- [x] Fade a page's title and button on Apple TV while covers move past them.
- [x] Photograph every screen on iPhone, iPhone Duo, iPad, and Apple TV and check spacing, alignment, and readability, including highlighted buttons.
- [x] Check every main screen and the player at the size of iPhone Duo's inner display, upright, sideways, and beside another app. Wide, short screens show a lower title picture, so the buttons below it stay in view.
- [x] Confirm successful playlist additions with a plain-language message.
- [x] Unify loading, empty, error, and retry presentation across primary screens.
- [x] Map technical errors to plain-language messages and keep raw details out of default UI.
- [x] Keep each Home load's failure visible instead of letting other rows clear it, and explain an empty library instead of loading forever.
- [x] Never show stopped requests (leaving a screen, changing a filter) as connection failures.
- [x] Sign in an Apple TV or another device from a signed-in iPhone or iPad: scan the picture on the TV, or type its code in Profile. The app always asks before signing the device in.
- [x] Invite someone from Profile on iPhone and iPad, for people who manage the library. The app creates an ordinary account with a temporary password and makes a link to send. The link opens a web page that explains how to get the app, then opens the app, where the guest chooses their own password. That ends the temporary one, so the link stops working.
  - [x] Keep the details after the link's `#`, which browsers never send to the website, and check in tests that the page and the app read the same link.
  - [x] Always show Invite Someone, and say who can invite people when this profile can't.
  - [x] List who hasn't joined yet, with a new link or a cancellation for each. Only accounts these invitations created can be changed or removed.
  - [x] List who joined, and delete someone's account there after asking. Accounts made elsewhere aren't listed. Guests can choose Ask to Delete My Account in Profile, which writes the message for them.
  - [x] Say when an invitation only works on the home Wi-Fi, and offer to set up watching away from home first.
  - [x] Link the page to Cinewisp in the App Store.
  - [x] Choose which libraries a guest sees when inviting them, and change it later. An account that can't be limited right away is removed again, so nobody sees more than was chosen. Checked against a real Jellyfin 12.4 server, also for collections that mix libraries.
- [ ] Open each Apple TV user's own profile automatically. Apple doesn't say whether existing sign-ins survive when an app starts keeping users apart, so this needs a physical Apple TV with two users before it ships.
- [x] Return to sign-in with a plain explanation when the server no longer accepts a saved sign-in.
- [x] Identify each device to the server as iPhone, iPad, or Apple TV with the installed app version, so Quick Connect approvals and the server's device list are recognizable.
- [x] Explain in plain language when a server has not finished its first-time setup instead of showing a generic unreadable-response error.
- [x] Keep sign-in working after signing out or after a rejected sign-in without relaunching the app.
- [x] Use one player presentation coordinator and avoid stacked full-screen covers.
- [x] Verify that Menu closes the chapter panel before closing playback on Apple TV with fixtures.
- [x] Verify Apple TV focus across primary tabs, My Lists, music navigation, and the playback timeline; verify Browse and player Back restoration with fixtures.
- [x] Give primary interactive cards a combined VoiceOver label and logical reading order.
- [x] Respect Reduce Motion for Apple TV focus effects and sign-in options.
- [x] Continue large pictures behind the side bar on iPhone Duo and iPad instead of leaving an empty strip.
- [x] Provide descriptive playlist action labels and 44-point item controls; verify the large-text playlist layout on iPhone and iPad and playlist navigation on Apple TV.
- [x] Keep item-detail metadata readable at accessibility text sizes and verify primary action touch targets on iPhone and iPad.
- [x] Give title pages an edge-to-edge picture, the title's own logo, one Play button, and small labeled actions for Start Over, Watched, Favorite, and Playlist.
- [x] Give shows a title page of their own, with a Play button that names the next episode.
- [x] Keep title pages inside the screen's margins: a wide picture used to stretch the page past both edges. Demo Mode now has a wide scene so a UI test can catch this.
- [x] Label the playback timeline seek control, isolate the open panel from other player controls, and test timeline navigation with the Apple TV remote.
- [x] Verify Dynamic Type and 44-point touch targets for primary navigation and item actions.
- [x] Review what VoiceOver reads and in which order, and what Apple TV highlights, across core workflows, including dialogs and player panels. Cards now say Favorite and Watched, lengths and episode numbers are whole words, every button has a name, and problems, waits, and the next episode are read out when they appear.
- [x] Keep Demo Mode and automated UI coverage current for the first navigation change.
- [x] Verify profile switching on iPad with test fixtures, including tapping the center of a profile row.
- [x] Apply a fixed accessible iOS Help toolbar dismissal, matching item-action widths, and native playlist editor actions with visible saving feedback; verify large-text Help and item actions plus playlist create/rename/cancel journeys on iPhone and iPad.
- [x] Use one non-overlapping iPhone/iPad player control row with accessible icon labels and 44-point targets; verify video controls in portrait/landscape and compact iPhone music controls at normal and largest text sizes.
- [x] Use one minimal, compact style on every iPhone, iPad, and Apple TV screen: shared spacing, corners, colors, cards, rows, panels, and buttons in `Shared/Design/`, with readable secondary text in light and dark. New screens use these values instead of choosing their own.
- [x] Review every screen against Apple's design and accessibility guidance: 44-point tap areas for small text buttons and the mini player, stronger accent contrast, visible names on player buttons, two-line card titles, and stacked layouts at the largest text sizes.
- [x] Keep pages consistent automatically: SwiftLint rules reject spacing, padding, fonts, colors, titles, and button styles outside `Shared/Design/`, and UI tests audit tap areas and spoken names on the main screens.
- [x] Walk through every screen on iPhone, iPad, and Apple TV again: popups fade below their title like pages do, hints sit below the field they explain, lists use outlined symbols, Details shows whether it's open, and Apple TV albums show their cover, artist, year, and song numbers like on iPhone.
- [x] Open Sort & Filter and a playlist's Options on Apple TV. Menus in the system's own top bar didn't open there, so these buttons belong to the page, and tests open them with the remote.
- [x] Sign in from the keyboard: its button goes from the name to the password, and then signs in.
- [x] Use plain words during setup ("library" and "address") and one clear "Connect to…" action.
- [x] Use the same app name in every platform's build, checked before each release.
- [x] Review long genre/studio and music-queue rows, and unsaved-edit dismissal on compact screens. Genres and the first three studios continue on the next line instead of outside the screen, long song names wrap, and a swipe no longer closes a popup with a half-typed password or address.
- [x] Scroll Home to the Recently Added movie in its UI journey instead of assuming it's already visible.

**Design guidance:** use Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), and
[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets) recommendations.
Prefer standard controls and unbordered toolbar symbols, consistent action sizes, one prominent
primary action, 44-point touch targets, and separate dismissal and save actions. Preserve
Apple TV's remote-friendly controls rather than copying iPhone toolbar layouts.

**Exit criteria:** a user can identify where to browse, find lists, manage a title, and return from playback without relying on hidden menus or platform jargon.

## Phase 4: Rich playback

- [x] Add trickplay thumbnail scrubbing.
- [x] Add chapters.
- [x] Add skip intro and skip credits using media segments.
- [x] Add playback-speed controls.
- [x] Add automatic tvOS frame-rate matching.
- [x] Add a next-episode prompt near the end of an episode.
- [x] Offer three subtitle sizes: Standard, Larger, and Largest. The device's own settings decide the color of the box behind the words, which stays readable over white, black, and busy pictures.
- [x] Keep subtitles and 10-second skip buttons in the small window, checked on iPad.
- [x] Show the subtitles of downloaded videos in the small window.
- [ ] Show the subtitles of downloaded videos over AirPlay. The app draws them itself, so they only appear on the device.
- [x] Show subtitles earlier or later, up to 5 seconds, from the Subtitles menu. The server counts their times from another moment, so the app draws text subtitles itself once they move; not over AirPlay.
- [ ] Add an audio timing offset if the playback engine supports one.
- [x] Tell the server which H.264 and HEVC videos Apple devices can show, so 10-bit H.264, 4:2:2 color, and interlaced videos are converted instead of playing as sound over a black screen. HEVC files labeled `hev1` are only repackaged.
- [x] Play movies and episodes that the library keeps in several files from beginning to end, and show their whole length. Jellyfin 12.4.0 counts such a title as watched after its first file and leaves it out of Continue Watching during the others, so Cinewisp corrects both. Checked against that server; the lists still can't show a length, because the server only gives the first file's.
- [x] Download all files of such a title together, and play them without a connection.
- [x] Play AV1 without conversion on devices that decode it in hardware.
- [x] Ask for a converted Dolby Vision video without a fallback picture on devices that can't show HDR.
- [ ] Evaluate server HDR-to-SDR fallback behavior and user preferences.

**Exit criteria:** the player offers reliable seeking and skip controls while correctly communicating Apple-device codec and HDR limitations to Jellyfin.

## Phase 5: Differentiating features

- [x] Add playlists with browse, create, rename, delete, item management, ordering, and automatic queue playback.
- [x] Add fixture-tested artist, album, and song navigation and a simple music player and queue.
- [x] Verify music playback, transcoding, and automatic queue advancement against Jellyfin 10.11.6 on iOS and tvOS simulators.
- [x] Restore sign-in and authenticated-request compatibility with Jellyfin 12.4.0 by sending the standard `Authorization` header instead of the legacy `X-Emby-Authorization` and `X-MediaBrowser-Token` headers that newer servers reject.
- [x] Show a song's lyrics in the music player, with the current line highlighted when the library knows the times, and play songs that go well with one from its menu. Checked against Jellyfin 12.4.0.
- [ ] Add SyncPlay group playback.
- [ ] Add Live TV channel browsing and guide data.
- [ ] Add Live TV playback and recordings.
- [ ] Add DVR timer creation and management.
- [x] Find subtitles from inside a video: the best matches first, in plain words, only for people the library allows. The new ones show as soon as the server has them. Searching was checked with Jellyfin 12.4.0; adding was only checked against a simulated server, because the test server has no subtitle service.
- [ ] Add a found subtitle on a server with a subtitle service.
- [x] Offer "Continue watching in Cinewisp" and "Play a title in Cinewisp" to Siri and Shortcuts, and the titles on Home to Spotlight on iPhone and iPad (iOS 18 and later). They're forgotten when someone signs out or switches profiles. Demo Mode offers nothing to the system, because its titles aren't real.
- [x] Show the trailers and extras a library has on the title page, named in plain words, playing with one tap. Trailers that only exist on a website are left out, because they would open a browser.
- [x] Add a Home Screen widget for iPhone and iPad that shows up to two titles to continue, or the newest ones, and plays them with one tap.
- [ ] Add multi-server content search.

**Exit criteria:** at least one differentiating workflow—music, playlists, SyncPlay, or Live TV—is complete and usable on iOS and tvOS.

## Phase 6: Offline and large-library support

- [x] Add explicit offline download controls, the space they use, and a stop before the device is full.
- [x] Add background transfers, progress, pausing, retry, and cleanup.
- [x] Keep pictures and library pages for when there's no connection. Pictures have a folder of up to 250 MB, and pages one of up to 100 MB, both separate for each profile, outside backups, and emptied when the profile leaves. Answers to searches are never kept.
- [x] Browse without a connection: every page someone opened before, and the full list of titles in each movie and show library, up to 5,000, which the app saves while it has nothing else to do. A note says that it's from the last time.
- [x] Open the page of a title that nobody opened before without a connection, with its cast and episodes. While it has nothing else to do, the app saves them once a week for up to 5,000 movies and shows, and as many seasons and episodes, in each library.
- [x] Search without a connection, in everything that was saved. Names that begin with the word come first, and a note says that the library can't be reached.
- [x] Support offline playback for the person who downloaded, and resume synchronization.
- [x] Keep the list of downloads when it can't be read yet, such as before the first unlock, and offer another try when a converted video ends early.
- [x] Continue an original file where it was paused, also when someone resumes right away. Its place was still being saved then, and it started over.
- [x] Continue a video that the server converts where it was paused. It arrives in pieces of a few seconds, so a pause or a lost connection only costs the piece that was on its way.
  - [x] Ask for nothing more after a pause. On a busy device, the next pieces could still start for a moment.
- [x] Do the same over a secure web address that uses HTTP/2. iOS asks for all pieces at once there, and the last of a 10-minute film waited almost a minute for the server, which may also convert again for pieces far ahead. So the app asks for three at a time while it's open, and leaves the system a time for each of the others when it closes, a little slower than they arrived.
- [x] Start a waiting download again by itself after a moment without the library. It waited until someone opened the app again or the device found another network.
- [x] Save data: a smaller picture when someone chooses it, downloads that wait for Wi-Fi, and nothing loaded ahead on mobile data.
- [x] Show a list from the last time when the library takes longer than half a second, and bring it up to date when the answer comes.
- [x] Keep very long lists quick, with a test of 20,000 titles. Each page used to look through all the titles before it, which took a second in total and now takes 20 milliseconds.
- [ ] Measure browsing and searching a real library of several thousand titles on an older Apple TV.

**Exit criteria:** offline items can be downloaded, discovered, played, removed, and reconciled with server state without breaking online use.

## Phase 7: Playback-engine evaluation

Cinewisp plays everything with Apple's own player, and the server converts what that can't play. Another engine, such as MPV or VLC, only makes sense if many videos still fail.

- [x] Measure which videos still fail, by container, codec, audio, subtitles, and HDR. In January 2027, the app played 146 kinds from a real Jellyfin 12.4 library on a Mac and a simulated iPhone, with a check of the picture, sound, subtitles, skipping, and the end of each.
  - [x] Play the sound of every MP4. Apple's player finds none when it's MP3 or an unusual kind of surround sound, and showed these videos silently. The server now makes new sound for them, and the picture stays as it is.
  - [x] Notice the same in a download as soon as it arrives, and fetch it again with new sound while the server is there.
  - [x] Say right away that the rest of an incomplete file is missing. Viewers used to wait, and then read that the library was slow.
  - [ ] End a video on time when its clock starts late, such as a recording of a TV channel in MKV. Jellyfin 12.4.0 counts the time before the beginning as part of the length, and repeats the last pictures until then.
  - [ ] Show the picture from the start when the sound begins seconds later.
  - [ ] Measure Dolby Vision, and HDR on a real screen.

So no second engine is needed for now.

**Exit criteria:** a secondary engine is added only with recorded compatibility evidence, a review of its license, size, and security updates, and automated tests.

## Cross-cutting quality requirements

These always apply, so they have no boxes to tick.

- Maintain at least 85% line coverage for testable `CinewispCore` code.
- Keep SwiftLint clean in strict mode.
- Keep automated iOS UI tests for connection and critical user journeys reliable in CI.
- Keep `make demo` current with the latest user-visible features and run it without real credentials.
- Run iOS UI tests and Apple TV remote navigation UI tests in every required CI validation.
- Never log credentials, access tokens, private server URLs, or playback URLs containing secrets.
- Preserve keyboard, VoiceOver, Dynamic Type, focus, and contrast accessibility.
- Add analytics only with a privacy-preserving, opt-in design; do not add it by default.
- Document new permissions, background modes, entitlements, and App Store privacy implications.
- Test each playback change against representative direct-play, remux, transcode, subtitle, and audio fixtures.

## Project review follow-ups (December 2026)

Findings from a review of the code and CI history at `74f5e4f`. The app was not run as part of the review.
Items marked **Verify first** were inferred from the code and need confirmation with a real server or device
before changing behavior. Work already planned in other phases is not repeated here.

### Playback and interface fixes

- [x] Show the Next Episode prompt near the end of an episode whether or not a Skip button is visible, and offer the episode that follows in the series rather than the one being watched.
- [x] Resume from the last position when Try Again follows a mid-playback failure, and avoid reporting a failed player's position as the beginning.
- [x] Make audio and subtitle choices take effect. The server ignored them because the request did not name the media source, and external subtitles were never shown; verified with Jellyfin 12.4.0 on an iPhone simulator.
- [x] Use the server's prepared stream for direct streams instead of the original container, which AVPlayer may not support (for example, MKV). Jellyfin 12.4.0 already avoided this path; the fix protects other server versions.
- [x] Show a placeholder when artwork is missing or fails to load, instead of an endless spinner; use an item's main picture when it has no wide artwork.
- [x] Name the subtitle appearance menu "Subtitle Size" so it is distinct from the subtitle language menu.
- [x] Label recap and preview skip buttons accurately instead of "Skip Intro".
- [x] Describe songs as music on the lock screen, with artist, album, and next/previous controls. Physical-device appearance still needs verification.

### CI and release automation

- [x] Fix the Dependabot automation startup failure. GitHub blocks `pull_request_target` on public repositories by default, so the workflow now relies on pushes to `main` and a more frequent weekday schedule.
- [x] Get the full UI suite passing on the Xcode 27 simulators used by nightly and manual validation.
- [x] Open or update an issue automatically when nightly validation fails, and close it after a nightly run passes.
- [x] Show the latest build, test, and coverage results of `main` as badges in the README.
- [x] Add a small Xcode 27 UI smoke test to pull requests, which otherwise run UI tests with Xcode 16.4 and iOS/tvOS 18.5.
- [x] Shorten validation without dropping tests: a separate iPad job, three iPhone test groups, and building before the simulator starts.
- [x] Wait less in tests without dropping any: iPhone and iPad UI tests run without animations, playback tests watch at double speed, and the iPhone groups take about equally long. There are four, so that none reaches the point where the simulated iPhone fills the machine's memory.
- [x] Restart a GitHub simulator that is stuck on its startup screen, and skip the slow system report after a failed test.
- [ ] Automate signed TestFlight uploads, including entitlement and embedded-profile checks.
  - [x] Add a TestFlight workflow that signs, checks, uploads, and publishes release notes. The signing and checking steps were verified locally for Apple TV.
  - [ ] Add the signing details described in [Releasing](releasing.md), then verify the first upload for each platform.
- [x] Automate build numbers, release tags, and release notes.
- [x] Include `CinewispTVUITests` and `CinewispTopShelf` in SwiftLint.
- [x] Update `actions/upload-artifact` to a release that supports the current GitHub Actions Node.js runtime.

### Security and repository settings

- [x] Enable secret scanning, push protection, code scanning, and private vulnerability reporting; then update `SECURITY.md`.
- [x] Scan the app's Swift code every week. It takes about 16 minutes, so it doesn't run on pull requests. CodeQL can't scan Swift on macOS 27, so this uses macOS 15 and Xcode 16.4.
- [x] End the server session when a user signs out or removes a profile, while still signing out locally if the server is unreachable.
- [ ] Decide whether saved sign-ins should stay on one device instead of moving through device backups.
- [x] Add a license: anyone may read the code, and all rights are reserved.

### Code quality

- [x] Move playback logic from `PlayerView` into a testable controller and split the remaining interface into smaller views.
- [x] Split `AppState` into focused session, discovery, home, and playlist components.
- [x] Move demo and test fixtures behind a protocol and exclude them from Release builds, keeping `make demo` working.
- [x] Add unit tests for app-level logic outside `CinewispCore`: profiles, sign-out, expired sign-ins, paging, and search.
- [x] Add privacy-safe diagnostic logging and review silently ignored failures.
- [x] Remove the unused initial-discovery methods from `SavedServerStore`.

### Performance

- [x] Load library, music, and search results in pages instead of all at once; keep the viewer's place when returning to a list.
  - [x] Returning to a long list checks only its beginning, unless titles were added or removed.
  - [x] Music starts right away, and the rest of a long list joins the queue while the first song plays.
- [x] Cache artwork in memory and on disk, separated by profile and cleared at sign-out.
- [x] Save the pictures someone will probably reach next while nothing else needs the connection: the rest of Home, the pages of titles on Home, the next cards of a long list, and the beginning of each library.
  - [x] Wait while a video plays or any picture on screen is loading, load one at a time, and don't use mobile data, Low Data Mode, or Low Power Mode for it.
  - [x] Load the small pictures for dragging through a video ahead of time, once the video itself has plenty ready.
  - [x] Keep the pictures that were used last when the cache is full.
  - [x] Show the last Home right away at launch, and refresh it afterwards. Each profile has its own, which goes away with the profile.
  - [x] Prepare the next episode during the last minute, so it starts without a wait. Not while saving data, on a TV over AirPlay, or when nobody seems to be watching.
  - [x] Keep a title's details and seasons for a few minutes, so its page opens at once. Watching or marking anything on it loads it again.
- [x] Allow HEVC in the streaming profile to avoid unnecessary H.264 conversion, with or without subtitles. Jellyfin 12.4.0 times its text subtitles for TS streams, so Cinewisp corrects the subtitle playlists of MP4 streams itself; verified against that server. Over AirPlay, and after a playback problem, it asks for H.264 TS streams instead. HDR behavior remains part of Phase 4.

### Feature additions

- [x] Search as the user types, cancel outdated requests, and group results by type. Show suggestions and each profile's last five searches before typing.
- [x] Automatically play the next episode after a 15-second countdown, with a setting to turn it off.
- [x] Remember preferred audio and subtitle languages.
- [x] Start in the language someone expects: the one picked last in the app, then the one set in their account, then the device's, including its regional version (such as Brazilian Portuguese). Without sound in any of the device's languages, matching subtitles come on. Files that only hint at the version in a track's title are recognized for Spanish, Portuguese, French, and Chinese.
- [x] Offer plain-language video quality choices: Automatic, Save Data, and Best. Cellular behavior still needs verification on a physical device.
- [x] Show album artwork in music lists, the music player, and lock screen details.
- [x] Offer Start from Beginning next to Resume, and refresh where a video stopped as soon as its player closes.
- [x] Press and hold a title's picture to play, open details, mark as watched, favorite, or add to a playlist. Every screen showing the title updates.
- [x] Remove a title from Continue Watching. Jellyfin can only do this by forgetting where the viewer stopped, so the app asks first; verified with Jellyfin 12.4.0, which keeps favorites and works for movies and episodes.
- [x] Show pictures of the people in a title, and open everything else they're in; verified with Jellyfin 12.4.0.
- [x] Ask "Are you still watching?" after three episodes start by themselves.
- [x] Add a sleep timer for videos and music: 15, 30, 45, or 60 minutes, or the end of what's playing.
- [x] Shuffle and repeat music, from song lists, music playlists, and the music player.
- [x] Keep the names of highlighted music buttons readable on Apple TV; they were white on white.
- [x] Explain the problem when a resumed video can't be reached after the server prepared it, and when a playing video stops arriving. Both could wait forever; both now offer Try Again, which also looks for the server again.
- [x] Show subtitles from the first line on Apple TV. Its player often turned them off just after a video was ready; checked with real video in eight fresh starts.
- [x] Start videos sooner: the picture no longer waits for the start report or the subtitle list, and HEVC videos with subtitles start without conversion (0.4 instead of 1.6 seconds with a small test video on a one-core server).
- [x] Resume a converted video with one conversion. The server often converted the beginning first, only to throw it away and start again at the right place; the picture now shows after about 0.5 to 1 second instead of 2.4 with a small test video. Over AirPlay, the other screen asks the server itself, so the server can still start twice there.
- [x] Let go of a video as soon as it's closed. It kept loading for a moment, which made the server convert again for nobody.
- [x] Land within a second when skipping or resuming. The player could land at the nearest keyframe, 8 seconds away in the test video.
- [x] Keep Dolby Digital surround sound when a video is only repackaged.
- [x] Add a mini player for browsing while listening on iPhone and iPad, attached to the tab bar on iOS 26.1 and later. On Apple TV, closing the player still stops music.

## MVP App Store submission checklist

Work through these groups in order; mark items complete only after verification.

### 1. Stabilize validation

- [x] Get reliable results from GitHub's machines. They sometimes can't start the app, or can't close it after the last test, so the UI tests then try once more.
  - Failed UI test result bundles are retained for diagnosis when available; verify the artifacts on a real failure before relying on them.
  - The captured iPhone failure timed out while Xcode was initiating its first app launch. CI now waits for the selected simulator to finish booting before testing; determine whether this improves reliability across repeated runs.
  - [x] Remove automatic local validation from feature-branch pushes; require full GitHub PR validation before merge.
  - [x] Show simulator preparation, building, testing, and privacy verification as separate CI steps with phase timing summaries; reuse each job's build without rebuilding for tests.
  - [x] Balance the existing iPhone shards using recorded test durations, preserving complementary selections and automatic inclusion of new tests.
  - [x] Run pull request UI tests on the faster `macos-15` runner and cover the Xcode 27 simulators nightly.
  - [x] Stop repeating full validation after merges; pull requests must already pass while up to date with `main`.
  - [x] Skip fixed UI test pauses when the expected element is already on screen.
  - [x] Start iPhone UI tests signed in unless they cover sign-in; keep password, Quick Connect, and sign-out coverage.
  - [x] Split iPhone UI tests into connection, profile, library, and playback classes, and balance the CI groups by class.
  - [x] Reuse local UI build output and running simulators, and add `make test` and `make ui-test` for focused checks.
  - [x] Run the iPad-only UI tests nightly; they were previously always skipped in GitHub validation.
  - Check nightly validation results: iOS and tvOS 27 UI problems can surface there after merge.
  - Measure the new CI durations before claiming a speedup. A prior successful run included substantial Xcode startup and teardown time in addition to test execution; separate phases make these delays easier to diagnose but do not establish their cause.

### 2. Finish the user experience

- [x] Verify the public GitHub Pages support and privacy pages published from `docs/`.
- [x] Let people ask for help by email, without a GitHub account.
- [x] Make privacy and support information accessible in the app, including before sign-in and on Apple TV.
- Notes from checking on real devices:
  - A real-library iPhone simulator test reproduced a playback artwork crash: the system requested the image on a background queue while the callback was main-actor isolated. A sendable callback restored picture and sound in the simulator. The user subsequently confirmed video playback on the physical iPhone in TestFlight build 3; other physical-device workflows remain open.
  - Demo Mode supplies playback artwork so UI tests exercise the system's background artwork requests rather than skipping this integration.
  - Physical-iPhone diagnostics showed audio-session setup failing before playback because the playback category was explicitly given incompatible routing options. The user confirmed video works in TestFlight build 3 using implicit audio routing; music and external audio still need physical-device verification.
- [x] Fix what a second review before release found:
  - [x] Keep a video closed when it's closed while its sound, subtitles, or quality change, and stay on a playlist's video when it breaks off.
  - [x] Save the place in a downloaded video while it plays, because the system can end the app at any time.
  - [x] Let music start after its screen closes, and show the right cover on the Lock Screen after a quick change of song.
  - [x] Close one person's pages and search results when someone else chooses their profile, and let the other people go on when one sign-in ends.
  - [x] Keep waiting downloads waiting without a connection, and keep a sign-in code valid through a short interruption.
  - [x] Say when a server's security certificate is out of date or not trusted, instead of suggesting a wrong address.
  - [x] Never replace the password of someone who already joined, and only call someone a guest when the server says so.
  - [x] Show the music controls without scrolling with an iPhone on its side, and put them above the queue on an upright iPad.
  - [x] Leave out Live TV and book libraries, which had nothing to open.
- [x] Fix what a look at every screen on iPhone, iPad, and Apple TV found, with sample titles and a real library, at normal and large text sizes:
  - [x] Show each library as its name over a scene from it, instead of pictures that repeat the name or are blank. Playlists are only in My Lists.
  - [x] Play a playlist title by choosing its row. Its menu opens the page, moves it, or removes it.
  - [x] Give albums and playlists the same Play All, Shuffle, and Add Titles buttons, and number an album's songs.
  - [x] Use full-size buttons in messages, and keep buttons readable while they can't be used yet.
  - [x] Line up the rows in Profile, and open Sign In Another Device as a page like the rows next to it.
  - [x] Keep lists clear of the iPad sidebar, and the whole sign-in code on an Apple TV screen.
  - [x] Open titles from every list. After a genre, or Recently Added on Home, choosing a title or a person did nothing.
  - [x] Keep pictures at the top of a page clear behind the time, instead of under a frosted strip, and the time white on them.
- [x] Fix what looked out of place on every screen of iPhone, iPad, and Apple TV:
  - [x] Fade everything that scrolls up before it reaches the time, the buttons, or the iPad tab bar, and show a title's name there once its picture is gone.
  - [x] Use one page color in light mode, with gray rows and boxes on it, instead of switching between white and gray.
  - [x] Say "Looking…" on the button that searches for a library, in words that stay readable on a button that can't be used yet.
  - [x] Line up the next episode with its heading, without a sliver of the one before.
  - [x] Keep the Apple TV Home background with the large title for as long as that title shows, and move the name below a highlighted picture out of its way.
  - [x] Outline pictures on iPhone and iPad so white ones don't blend into a white page, and keep the progress bar visible on them.
  - [x] Say "Continue Watching" once on Home, and give names in rows two lines like in a library.
  - [x] Open Music with its albums and artists instead of three rows on an empty page, and crop album covers the same way everywhere.
  - [x] Start pages closer to the top on iPhone and iPad.
  - [x] Line up names of Apple TV pages with the covers below them. Pages with a list keep the name above it, in the middle.
  - [x] Keep the Apple TV highlight off "Change" while a sign-in code shows, and fit the page for typing an address on the screen.
  - [x] Line up symbols in Play All and Shuffle, the rows under Details, and the message about a slow video on an iPhone held sideways.
- [x] Let people try everything free for 30 days, starting with the first thing they play, and then buy the app once.
  - [x] Explain the length, what stops, and the price before the trial starts, as App Review Guideline 3.1.1 asks.
  - [x] Ask before anything plays, wherever it was started from, and never interrupt something that's playing.
  - [x] Mention the last three days on Home, and offer the purchase and Restore My Purchase in Profile.
  - [x] Keep playing when the App Store can't be reached and the trial hasn't started, so nobody is locked out by mistake.
  - [x] Say so when purchases are turned off on the device, and where to turn them on, instead of blaming the connection.
  - [x] Say so when the trial, the purchase, or a restore doesn't finish. The App Store can turn down a correct password without telling anyone.
  - [x] Create both purchases in App Store Connect. Apple approved them with iPhone and iPad version 1.0.

### 3. Prepare release builds

- [x] Build unsigned iOS and tvOS Release archives and check their SDK versions in validation.
- [x] Validate distribution signing, App Group capabilities, and complete store icon assets.
  - [x] Use Cinewisp branding in the app, Demo Mode, and support/privacy pages; share the registered app identifier between iOS and Apple TV for one App Store listing.
  - [x] Use Cinewisp names for the project, targets, schemes, core module, source folders, Demo Mode simulator, and validation tooling while preserving Apple identifiers and saved-storage keys.
  - [x] Configure automatic signing with a consistent team for iOS, Apple TV, and Top Shelf, and check the app/extension App Groups against shared storage.
  - [x] Supply and check the opaque 1024×1024 iOS store icon, 400×240 Apple TV home-icon layers at 1x/2x, and 1280×768 Apple TV store-icon layers.
  - [x] Give the Apple TV icon separate glow, ring, and play layers, so it moves in depth when it's highlighted. The release check refuses identical layers.
  - [x] Supply and check the Top Shelf pictures and the extension's required `arm64` capability, which App Store Connect validation rejected as missing; signed builds of both apps then passed Apple's validation. Both pictures come in 4K size too, after App Store Connect noted the missing wide one (ITMS-90471).
  - [x] Verify the shared app identifier and one Cinewisp App Store Connect record with iOS and tvOS.
  - [x] Register `io.github.benbaran.easyfin.topshelf` and verify its saved shared App Group association; leave the unused old `.tv.topshelf` identifier unchanged.
  - [x] Verify a usable Apple Distribution identity and local signed App Store exports for iOS and tvOS, including the Apple TV app and Top Shelf signatures, identities, profiles, and shared App Group entitlements.
  - Automatic Apple TV development signing requires a registered device. Device-free distribution archiving was verified with manually managed App Store profiles and temporary manual signing settings; the repository's automatic defaults are unchanged.
  - A tested unsigned Apple TV archive export omitted signed App Group entitlements despite reporting success. Do not use that path for upload; inspect the actual signed entitlements and embedded profiles.
  - Apple TV prerelease installations using the former separate `.tv` identifier require a fresh sign-in; private settings and default Keychain access do not automatically migrate to the shared identifier.
- [x] Sign and upload iOS and tvOS distribution archives using an SDK accepted by App Store Connect.
  - [x] Upload iOS version 1.0, build 1, and verify that it finished TestFlight processing.
  - [x] Upload iOS 1.0 (3) with the audio-session correction; the user confirmed video playback on the physical iPhone.
  - [x] Upload iOS and Apple TV 1.0 (136) with the shared compact style and design review. Apple validated and accepted both, after the full UI suites passed on iPhone, iPad, and Apple TV simulators.
  - [x] Upload iOS and Apple TV 1.0 (139) with the new Home and video players. Apple accepted both uploads, after the iPhone and Apple TV UI suites passed on simulators.
  - [x] Upload iOS and Apple TV 1.0 (141) with the everyday conveniences. Apple accepted both uploads, after the iPhone and Apple TV UI suites passed in CI.
  - [x] Publish iPhone and iPad version 1.0 (160) in the App Store on 2026-12-28.
  - [ ] Publish the Apple TV version, which Apple is still reviewing.
  - Physical iPad and Apple TV testing remain open.
- [ ] Test release builds on physical iPhone, iPad, and Apple TV devices through TestFlight.

### 4. Prepare the submission

- [x] Bundle approved UserDefaults API reasons in iOS, tvOS, and Top Shelf, with automated build-output verification.
- [x] Review data sent to media servers and complete App Store privacy disclosures.
- [x] Prepare screenshots, descriptions, and other required store metadata.
- [x] Prepare authorized review media and working App Review access.

## Mac version (after 1.0.2)

A native Mac app in this project: the same Cinewisp, with one name, one App Store page, and shared code, but screens made for a Mac. The iPad app on a Mac can't send videos to every TV. A Mac Catalyst copy could, but the owner found it a poor Mac app.

A trial compile of the iPhone and iPad code for macOS found no errors in the shared `CinewispCore` code, and 83 errors in 20 of the app's 55 files. Most are in the player, the video picture, and the shared styles. Fixing them will reveal more.

### 1. First, 1.0.2 for iPhone and iPad

- [x] Confirm AirPlay from an iPhone to a real TV. The owner tried build 174 with a Roku TV.
- [x] Release 1.0.2 with the AirPlay fixes. Apple approved it by December 31, 2026.

### 2. Get it running

- [x] Add a macOS app target with the iPhone app's bundle identifier, so both can share an App Store page.
- [x] Share models, playback, and screens where they suit a Mac. Keep what differs in Mac files instead of adding conditions everywhere.
- [x] Turn on the App Sandbox, which the Mac App Store requires, and allow only what the app needs.
  - `com.apple.security.network.server` is one of those, although the app runs no server: without it, macOS blocks the answers when the app looks for a library at home. App Review asked about it, and the review notes explain it.
- [x] Check that a sign-in survives an update of the sandboxed app, and that the sandbox lets the app hear back from a library.
- [x] Check with the real app that it finds a library on the home network. The owner's Mac found theirs.
- [x] Build the Mac app and run its own UI tests on every pull request.
- [x] Run the app's unit tests on the Mac too, before those on an iPhone simulator.

### 3. Design it for a Mac

The owner's verdict on the Mac Catalyst copy was that the interface didn't match what people expect from a Mac app. [Designing Cinewisp for the Mac](mac-app-design.md) has the research and the decisions.

- [x] Research Apple's guidance and similar Mac apps.
- [x] Use a sidebar instead of tabs, and fill the width of the window with columns.
- [x] Put every command in the menu bar, with the usual shortcuts, and the common ones in right-click menus.
- [x] Use Mac text sizes and controls, and menus and popovers instead of iPad sheets.
- [x] Search from the toolbar, with ⌘F.
- [x] Add a separate Settings window, opened with ⌘,.
- [x] Remember the size and place of both windows, and the place on a page when going back.

### 4. Build the player

- [x] Play in one window of its own, with full screen, Picture in Picture, and controls that step aside.
- [x] Support the space bar and the arrow keys.
- [x] Swipe with two fingers to skip, and use the space bar for music in the main window.
- [x] Check with a real trackpad that swiping feels right. The owner tried it.
- [x] Tell the library where someone stopped when they quit while something plays.
- [x] Offer the same subtitles, audio, chapters, speed, quality, and sleep timer as on an iPhone. The owner changed subtitles and sound in real videos.
- [x] Send videos to a TV with AirPlay, and keep browsing meanwhile. The owner did so with the Roku TV that refused the iPad app.
- [x] Let the owner try a copy before going on. The first round found nothing wrong.
- [ ] Finish the list at the end of the design guide.

### 5. Check the rest

- [x] Sign-in with a real library.
- [x] Profiles with a real library.
- [ ] Music with a real library.
- [x] Invite people from a Mac, from the File menu or Settings.
- [x] Open an invitation on a Mac, where the guest chooses a password. The app used to open and then do nothing.
- [ ] Say on the invitation page that a Mac works too, once a version that opens invitations is in the Mac App Store.
- [x] Keep downloads going when the app quits. A sandboxed copy quit during the first of three files. macOS fetched the rest, and the app had all three after it opened again.
- [x] Downloads from a real library, also after quitting and without a connection.
- [x] Leave the widget out of the first version. The sidebar and the Dock icon already open the app in one click.
- [x] Names for VoiceOver, checked by a UI test, and no words that only suit a touch screen.
- [x] Light and dark mode, and the smallest window. Every full test run takes pictures of all three.
- [x] Show Collections once in the sidebar, also when the library has a Collections library of its own.
- [x] Very wide and tall windows. A title's picture grows with the window, and is never taller than the whole picture.
- [x] Open a title from Siri, Spotlight, or a link while another title is open. Before, the old one stayed. The fix is in the code that all devices share.
- [x] Go back with ⌘[, refresh any page with ⌘R, and find every player choice in the menu bar.
- [x] Review names, values, and order for VoiceOver. As far as we know, macOS doesn't enlarge the text of apps from other companies, so there's nothing to do for that.
- [x] Mac UI tests and Demo Mode (`make demo-mac`).

### 6. Sell it once

- [x] Find out whether the existing purchases carry over to the Mac. Apple says that purchases [can be shared](https://developer.apple.com/help/app-store-connect/configure-in-app-purchase-settings/overview-for-configuring-in-app-purchases) by the platforms of one app, and one of its engineers says that a native Mac app [can use the iPhone app's identifier](https://developer.apple.com/forums/thread/751188). The sandbox test below has to confirm it.
- [ ] Test the free trial, buying, restoring, and Family Sharing with a sandbox account. In TestFlight on macOS 27.3, Apple's test store refuses the owner's Apple Account (`AMSServerErrorDomain -5000`) after accepting the password, and StoreKit reports a cancellation. [Another app's testers](https://github.com/we-promise/swift-sure/issues/33) saw the same on iOS 27 until the account's first test purchase on iOS 26.

### 7. Release it

- [x] Build the Mac app for the App Store on every pull request, and check its sandbox, category, version, and icons.
- [x] Teach the signing scripts what a signed Mac package looks like.
- [x] Create the Mac Installer Distribution certificate and the App Store profile, then sign a package and check it.
- [x] Say in the privacy policy that Cinewisp is also on the Mac.
- [ ] Say so on the website, once people can get it.
- [x] Prepare Mac screenshots and text for the same App Store page. They show freely licensed films.
- [x] Add the Mac to the App Store record. The owner approved it on December 31, 2026. Once both versions are approved, the Mac can't be removed from it again.
- [x] Upload to TestFlight. Build 197 was the first one for the Mac.
- [x] Submit for review. The owner tried a local copy, because nothing plays in TestFlight without the free trial, and then approved sending version 1.0.2 on December 31, 2026.
- [ ] Release it once Apple has approved it.

**Exit criteria:** it feels like it was made for a Mac, and someone who bought Cinewisp on an iPhone can install it, sign in, watch, and send a film to a TV, without paying again or reading instructions.

## Project organization (after the Mac app merges)

One pull request for each group, in this order. Nothing changes for the people who use the app, and every existing test has to pass.

- [x] Link `CinewispCore` as the package it is, instead of compiling its files into every app one by one.
- [x] Sort the app's code into `Shared` (by feature), `iOSAndTV`, `iOS`, `tvOS`, and `Mac` folders that Xcode follows by itself. The folder decides which apps get a file.
- [x] Split `Style.swift`, `PlaybackController.swift`, `JellyfinClient.swift`, and its tests by purpose, and move code out of files where nobody would look for it.
- [x] Give the title page its own model, as Home and Search have, and share how iPhone and Mac settings are saved.
- [x] Let Demo Mode and UI tests use a pretend server behind the normal connection, instead of asking "is this Demo Mode?" throughout the app.
- [x] Limit the size of files in the automatic checks, keep build settings in one shared file, and add a one-page guide to where code belongs.

## Code and test improvements

From a review of the code and the tests in December 2026, in this order.

- [x] Drop answers that arrive after someone else's profile opened, in one place for every model.
- [x] Keep every saved choice in the storage the app was given, so Demo Mode and tests never change someone's real choices.
- [x] Test what goes wrong partway: late answers, double taps, a full device, and signing out.
- [x] Split `DownloadsModel` and `AppState` by purpose.
- [x] Move the last server requests out of screens and into models, and check that automatically.
- [x] Run the app's tests on the Mac too, before the slower UI tests, and report how much of the app they reach.
- [x] Share one definition among the iPhone test jobs, and let the compiler check thread safety wherever it can.
- [x] Check the app's requests against a real Jellyfin server every night.
- [x] Photograph every main screen on each device every night, so a change in layout is easy to spot.
- [x] Replace fixed pauses in tests, and limit how long one test may take.
- [x] Split the Apple TV UI tests by feature, and share one pretend server design among the tests.

## Verified Jellyfin references

- [Stable Jellyfin OpenAPI specification](https://api.jellyfin.org/openapi/jellyfin-openapi-stable.json)
- [Jellyfin client codec support](https://jellyfin.org/docs/general/clients/codec-support/)
- [Jellyfin transcoding documentation](https://jellyfin.org/docs/general/post-install/transcoding/)
- [Jellyfin client guidance](https://jellyfin.org/docs/general/clients/)
- [Jellyfin Swiftfin player documentation](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/players.md)
- [Jellyfin Swiftfin library support](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/libraries.md)

API availability does not imply that Cinewisp should implement every endpoint immediately. Phases prioritize reliability and table-stakes usability before differentiating features.
