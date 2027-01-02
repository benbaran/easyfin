#!/usr/bin/env bash
# Starts a real Jellyfin server with a tiny made-up library, and checks the app's requests against it.
# The server is new each time, is reachable only from this computer, and disappears at the end.

set -euo pipefail

server_app="${1:-/Applications/Jellyfin.app}"
programs="$server_app/Contents/MacOS"
if [[ $# -gt 1 || ! -x "$programs/jellyfin" ]]; then
    echo "Usage: $0 [JELLYFIN_APP]" >&2
    echo "Get the app with 'brew install --cask jellyfin', or from https://jellyfin.org/downloads." >&2
    exit 1
fi
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-server.XXXXXX")"
# The server compares addresses letter by letter, and this one can hold a link or a doubled slash.
work_dir="$(cd "$work_dir" && pwd -P)"
port="${CINEWISP_TEST_SERVER_PORT:-18097}"
address="http://127.0.0.1:$port"
password="only-for-this-test"
server_pid=""

finish() {
    local status=$?
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    if [[ "$status" != 0 ]]; then
        echo "==> The last of what the server wrote" >&2
        tail -40 "$work_dir/server.log" >&2 2>/dev/null || true
    fi
    rm -rf "$work_dir"
}
trap finish EXIT

if curl -s --max-time 2 "$address" >/dev/null; then
    echo "Something else already uses port $port. Choose another with CINEWISP_TEST_SERVER_PORT." >&2
    exit 1
fi

echo "==> Making a small library"
media="$work_dir/media"
ffmpeg() { "$programs/ffmpeg" -hide_banner -loglevel error -nostdin -y "$@"; }
mkdir -p "$media/Movies/Open Skies (2020)" "$media/Movies/Quiet Harbor (2021)" \
    "$media/Shows/Harbor Lights/Season 01" "$media/Shows/Harbor Lights/Season 02" "$media/Music/The Testers/First Album"
printf '1\n00:00:01,000 --> 00:00:05,000\nHello from the harbor.\n' >"$work_dir/words.srt"
picture=(-f lavfi -i "testsrc=size=320x180:rate=24:duration=40")
sound=(-f lavfi -i "sine=frequency=440:duration=40" -f lavfi -i "sine=frequency=660:duration=40")
# Apple's player can't open this container, and it has two languages and three subtitles, two of them alike.
ffmpeg "${picture[@]}" "${sound[@]}" -i "$work_dir/words.srt" -map 0:v -map 1:a -map 2:a -map 3:s -map 3:s -map 3:s \
    -c:v libx265 -x265-params log-level=error -preset ultrafast -c:a flac -c:s srt \
    -metadata:s:a:0 language=eng -metadata:s:a:1 language=fra -metadata:s:s:0 language=eng \
    -metadata:s:s:1 language=spa -metadata:s:s:2 language=eng \
    "$media/Movies/Open Skies (2020)/Open Skies (2020).mkv"
# This one plays as it is, in either language.
ffmpeg "${picture[@]}" "${sound[@]}" -map 0:v -map 1:a -map 2:a -c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a aac \
    -movflags +faststart "$media/Movies/Quiet Harbor (2021)/Quiet Harbor (2021).mp4"
ffmpeg -f lavfi -i "testsrc=size=200x300:duration=1" -frames:v 1 "$media/Movies/Open Skies (2020)/poster.jpg"
cat >"$media/Movies/Open Skies (2020)/movie.nfo" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<movie>
  <title>Open Skies</title><year>2020</year><plot>A pilot comes home.</plot>
  <genre>Drama</genre><studio>Test Pictures</studio>
  <actor><name>Sam Example</name><role>Pilot</role><type>Actor</type></actor>
</movie>
EOF
cat >"$media/Movies/Quiet Harbor (2021)/movie.nfo" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<movie><title>Quiet Harbor</title><year>2021</year></movie>
EOF
for episode in "01/S01E01" "01/S01E02" "02/S02E01"; do
    cp "$media/Movies/Quiet Harbor (2021)/Quiet Harbor (2021).mp4" \
        "$media/Shows/Harbor Lights/Season ${episode%/*}/Harbor Lights ${episode#*/}.mp4"
done
# This one is in two files, which the server lists as one episode.
season="$media/Shows/Harbor Lights/Season 01"
mv "$season/Harbor Lights S01E02.mp4" "$season/Harbor Lights S01E02 - part1.mp4"
cp "$season/Harbor Lights S01E02 - part1.mp4" "$season/Harbor Lights S01E02 - part2.mp4"
# This one also holds its own words.
ffmpeg "${picture[@]}" "${sound[@]}" -i "$work_dir/words.srt" -map 0:v -map 1:a -map 2:a -map 3:s -map 3:s \
    -c:v libx264 -preset ultrafast -pix_fmt yuv420p -c:a aac -c:s mov_text -metadata:s:a:0 language=eng \
    -metadata:s:a:1 language=fra -metadata:s:s:0 language=eng -metadata:s:s:1 language=spa -movflags +faststart \
    "$media/Shows/Harbor Lights/Season 02/Harbor Lights S02E01.mp4"
for track in 1 2 3; do
    ffmpeg -f lavfi -i "sine=frequency=$((track * 220)):duration=5" -metadata title="Song $track" -metadata track="$track" \
        -metadata artist="The Testers" -metadata album_artist="The Testers" -metadata album="First Album" \
        "$media/Music/The Testers/First Album/0$track - Song $track.flac"
done
printf '[00:01.00]First words\n[00:03.50]Second words\n' >"$media/Music/The Testers/First Album/01 - Song 1.lrc"

echo "==> Starting the server"
mkdir -p "$work_dir/config"
cat >"$work_dir/config/network.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<NetworkConfiguration>
  <InternalHttpPort>$port</InternalHttpPort>
  <PublicHttpPort>$port</PublicHttpPort>
  <AutoDiscovery>false</AutoDiscovery>
  <LocalNetworkAddresses><string>127.0.0.1</string></LocalNetworkAddresses>
</NetworkConfiguration>
EOF
"$programs/jellyfin" --datadir "$work_dir/data" --configdir "$work_dir/config" --cachedir "$work_dir/cache" \
    --logdir "$work_dir/log" --nowebclient --ffmpeg "$programs/ffmpeg" >"$work_dir/server.log" 2>&1 &
server_pid=$!

token=""
ask() {
    local method="$1" path="$2" body="${3:-}"
    local -a contents=()
    [[ -z "$body" ]] || contents=(-H "Content-Type: application/json" -d "$body")
    curl -sS --fail-with-body --max-time 30 -X "$method" ${contents[@]+"${contents[@]}"} \
        -H "Authorization: MediaBrowser Client=\"Setup\", Device=\"Setup\", DeviceId=\"setup\", Version=\"1\"${token:+, Token=\"$token\"}" \
        "$address/$path"
}
wait_until() {
    local what="$1"
    shift
    for _ in {1..120}; do
        kill -0 "$server_pid" 2>/dev/null || { echo "The server stopped." >&2; return 1; }
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.5
    done
    echo "Waited too long: $what" >&2
    return 1
}
wait_until "the server starts" ask GET Startup/Configuration

echo "==> Setting it up"
ask POST Startup/Configuration '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}'
ask GET Startup/User >/dev/null
ask POST Startup/User "{\"Name\":\"ana\",\"Password\":\"$password\"}"
ask POST Startup/Complete
signed_in="$(ask POST Users/AuthenticateByName "{\"Username\":\"ana\",\"Pw\":\"$password\"}")"
token="$(jq -r .AccessToken <<<"$signed_in")"
user_id="$(jq -r .User.Id <<<"$signed_in")"
# Places in short videos aren't kept otherwise.
ask POST System/Configuration "$(ask GET System/Configuration | jq -c '.MinResumeDurationSeconds = 10')"
# Nothing here may ask the internet about made-up titles.
options="$(jq -nc '{LibraryOptions: {Enabled: true, EnableInternetProviders: false, TypeOptions:
    (["Movie", "Series", "Season", "Episode", "MusicArtist", "MusicAlbum", "Audio"] |
        map({Type: ., MetadataFetchers: [], ImageFetchers: []}))}}')"
for library in "Movies movies" "Shows tvshows" "Music music"; do
    read -r name kind <<<"$library"
    ask POST "Library/VirtualFolders?name=$name&collectionType=$kind&refreshLibrary=false&paths=$(jq -rn --arg path "$media/$name" '$path | @uri')" "$options"
done
ask POST Library/Refresh
has_everything() {
    ask GET "Items/Counts?userId=$user_id" | jq -e '.MovieCount == 2 and .EpisodeCount == 3 and .SongCount == 3' &&
        # The server can know the episodes before it lists their show, and list it before a search finds it.
        ask GET "Items?userId=$user_id&recursive=true&includeItemTypes=Series&searchTerm=Harbor%20Lights" |
        jq -e '.TotalRecordCount == 1' &&
        ask GET "ScheduledTasks?isHidden=false" | jq -e '[.[] | select(.Key == "RefreshLibrary") | .State] == ["Idle"]'
}
if ! wait_until "the server reads the library" has_everything; then
    ask GET "Items/Counts?userId=$user_id" >&2
    ask GET "ScheduledTasks?isHidden=false" | jq -c '.[] | select(.Key == "RefreshLibrary")' >&2
    exit 1
fi

echo "==> Checking the app's requests against Jellyfin $(ask GET System/Info/Public | jq -r .Version)"
cd "$repo_root"
CINEWISP_TEST_SERVER="$address" CINEWISP_TEST_PASSWORD="$password" swift test --filter CinewispServerTests
