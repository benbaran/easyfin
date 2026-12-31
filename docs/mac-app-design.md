# Designing Cinewisp for the Mac

The guide for the [Mac version](client-feature-checklist.md#mac-version-after-102). The owner tried a converted copy of the iPad app on December 30, 2026, and its interface wasn't what people expect from a Mac app. This page says what they do expect, and what Cinewisp will do about it.

## What the research says

**Apple's guidance for the Mac**

- The menu bar holds [every command](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos). Anything in a [toolbar](https://developer.apple.com/design/human-interface-guidelines/toolbars) or a [right-click menu](https://developer.apple.com/design/human-interface-guidelines/context-menus) is also there.
- [Menus](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) come in a fixed order and always show the same items. Those that don't apply are dimmed.
- A [sidebar](https://developer.apple.com/design/human-interface-guidelines/sidebars) has at most two levels, can be hidden, and has nothing important at its bottom.
- The [search field](https://developer.apple.com/design/human-interface-guidelines/search-fields) sits at the right end of the toolbar, and results appear while typing.
- [Settings](https://developer.apple.com/design/human-interface-guidelines/settings) are in their own window, opened from the app menu or with ⌘, and never from a toolbar button.
- [Text](https://developer.apple.com/design/human-interface-guidelines/typography) is normally 13 points, against 17 on an iPhone or iPad, and never below 10. Large titles are 26 points.
- [Full screen](https://developer.apple.com/design/human-interface-guidelines/going-full-screen) is the system's own, from the green button, the View menu, or ⌃⌘F.

**Similar apps**

| App | Worth copying | Worth avoiding |
| --- | --- | --- |
| Infuse | Marking, rating, and adding to a playlist from one menu | When it came to the Mac in 2021, people noticed that [Page Up and Page Down did nothing](https://community.firecore.com/t/version-7-macos-first-impressions/31936) and that going back lost their place. One said it felt [made for an Apple TV rather than a mouse](https://community.firecore.com/t/some-mac-interface-evolutions/32378), with small pictures |
| Apple TV | A [sidebar instead of tabs](https://9to5mac.com/2023/03/16/tv-app-mac-redesign/), and [controls that appear](https://support.apple.com/guide/tvapp-mac/atv31d6caa7/mac) when the pointer moves over the video | Few documented playback [shortcuts](https://support.apple.com/guide/tvapp-mac/atvc572afcf3/mac) |
| IINA | [Sound and subtitle choices](https://imore.com/iina-review-top-shelf-video-player-made-mac) that open beside the video without pausing it, trackpad gestures, and Picture in Picture | More settings than Cinewisp's viewers need |
| QuickTime Player | [Swiping with two fingers to skip](https://support.apple.com/guide/quicktime-player/keyboard-shortcuts-and-gestures-qtpa4808515d/mac), and arrow keys for the volume | Arrow keys that move a single frame |
| Moonfin, LiquidFin | [Right-click](https://apps.apple.com/us/app/id6761283970) and a key for going back | [A video that starts over](https://apps.apple.com/app/liquidfin/id6755673532) after leaving full screen |

Critics of converted iPad apps [say the same](https://daringfireball.net/2019/12/catalyst_two_months_in): standard shortcuts, controls, and window behavior are missing, so the app feels wrong even when it works.

These are opinions, often one person's, and the Infuse posts are from 2021. They show what to test, not what those apps are like today. Only Apple's guidance was treated as a rule.

## What Cinewisp will do

### The main window

```text
┌───────────────────┬──────────────────────────────────────┐
│ ● ● ●           ◧ │ ‹ ›  Movies         Sort ▾   🔍 Search│
│ Home              │ ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐   │
│ Favorites         │ │    │ │    │ │    │ │    │ │    │   │
│ Collections       │ └────┘ └────┘ └────┘ └────┘ └────┘   │
│ Downloads         │ ┌────┐ ┌────┐ ┌────┐ ┌────┐ ┌────┐   │
│ Library           │ │    │ │    │ │    │ │    │ │    │   │
│   Movies          │ └────┘ └────┘ └────┘ └────┘ └────┘   │
│   Shows, Music    │                                      │
│ Playlists         │                                      │
└───────────────────┴──────────────────────────────────────┘
```

- The sidebar replaces the tabs, and each part of the library has its own place in it.
- Pictures fill the width of the window: more columns when it's wide, never bigger pictures with empty space.
- Choices open as menus or small popovers beside what was clicked. Sheets from an iPad don't come along.
- Pointing at a picture shows Play and More. Right-clicking shows the same choices as the menu bar.
- Rows scroll with a trackpad, and show arrows for a mouse.
- Going back returns to the same place on the page.
- The profile is in the toolbar, not at the bottom of the sidebar.
- Music, or a video on a TV, has a bar along the bottom of the window that stays on every page.

### The player

- Videos play in one window of their own, so browsing continues in the other. Choosing another title replaces the video instead of opening more windows. Apple advises against opening windows without being asked, but its [sample for video apps](https://developer.apple.com/documentation/swiftui/customizing-window-styles-and-state-restoration-behavior-in-macos) plays this way too.
- The window has the shape of the video and no title bar over it, and can be dragged by the picture.
- Controls appear when the pointer moves and fade away with it. Subtitles, sound, speed, and AirPlay are one click away.
- Swiping sideways with two fingers moves through the video, in the direction of the fingers. The timeline shows where it will continue.
- Leaving full screen or Picture in Picture never restarts the video.
- Quitting tells the library where someone stopped, so another device continues there. It takes two seconds at most.

### Menus and shortcuts

| Menu | Holds | Shortcuts |
| --- | --- | --- |
| Cinewisp | About, Settings, Quit | ⌘, and ⌘Q |
| File | Play, Download, Add to a list or playlist, Close Window | ⌘W |
| Edit | The usual items, and Find | ⌘F |
| View | Home, Favorites, Collections, Downloads, Back, Refresh, sidebar, full screen | ⌘1 to ⌘4, ⌘[, ⌘R, ⌃⌘F |
| Playback | Play or pause, skip, volume, next episode, subtitles, sound, speed, quality, sleep timer | Space, ← and →, ⌘↑ and ⌘↓ |
| Window | The usual items, and the main window | ⌘M, ⌘0 |
| Help | Help, privacy, support | ⌘? |

Space also pauses music, or a video on a TV, while someone browses. It types a space in a text field, and presses the chosen button for people who move between buttons with the keyboard.

Space, ⌘↑, ⌘↓, ⌘0, and ⌃⌘F are the same as in Apple's TV app. The left and right arrows skip, as they already do in Cinewisp with a keyboard. Esc leaves full screen.

### Settings

One window with three panes: Watching, Profiles, and Cinewisp, which holds the purchase. Technical details stay behind Advanced, as on the other devices.

### What stays the same

The name, icon, colors, wording, and order of things. Someone who knows Cinewisp on an iPhone should recognize it at once.

## Suggested smallest system

macOS 15. Infuse and Moonfin ask for the same, and Apple's tools for a player window like this one start there. Arcfin and LiquidFin ask for macOS 26, which would leave out more people.

## Before the owner tries it

- [ ] Everything works with only the keyboard, including Page Up, Page Down, Home, and End.
- [x] Everything works with only a mouse that has no sideways scrolling. Rows of cards have arrows, and other rows continue on the next line.
- [x] Every command is in the menu bar. Only AirPlay isn't, because macOS offers it just as a button.
- [x] The smallest window looks right, in light and dark mode.
- [x] A very wide window looks right, checked with real pictures at 3440 × 1440. The screens of the test machines are too small to show it.
- [x] Full screen looks right. The owner tried it.
- [ ] No screen has iPad-sized text or buttons, or a sheet where a Mac would use a menu or a window.
- [x] Browsing and AirPlay work while a video plays.
- [x] Choosing another title works while a video plays. Four in a row used the same window.
