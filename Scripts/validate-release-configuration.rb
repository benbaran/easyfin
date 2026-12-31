require "json"
require "open3"

root = ARGV.fetch(0)

def check(condition, message)
  abort(message) unless condition
end

def plist(path)
  output, error, status = Open3.capture3("plutil", "-convert", "json", "-o", "-", path)
  check(status.success?, "Cannot read #{path}: #{output}#{error}")
  JSON.parse(output)
end

def image(path, width, height, opaque: false)
  check(File.file?(path), "Missing icon image: #{path}")
  output, error, status = Open3.capture3(
    "sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", path
  )
  check(status.success?, "Cannot inspect #{path}: #{output}#{error}")
  properties = output.scan(/^\s*(pixelWidth|pixelHeight|hasAlpha):\s*(\S+)\s*$/).to_h
  check(
    properties["pixelWidth"] == width.to_s && properties["pixelHeight"] == height.to_s,
    "Icon image must be #{width}x#{height}: #{path}"
  )
  check(!opaque || properties["hasAlpha"] == "no", "Icon image must have no alpha: #{path}")
end

def settings_file(path)
  File.readlines(path).filter_map { |line| line.match(/\A([A-Z_]+) = (.*)$/)&.captures }.to_h
end

objects = plist(File.join(root, "Cinewisp.xcodeproj/project.pbxproj")).fetch("objects")
project = objects.values.find { |object| object["isa"] == "PBXProject" }
shared = settings_file(File.join(root, "Config/Shared.xcconfig"))
check(
  shared["MARKETING_VERSION"].to_s.match?(/\A\d+(\.\d+){1,2}\z/) && !shared["CURRENT_PROJECT_VERSION"].to_s.empty?,
  "Config/Shared.xcconfig must set one MARKETING_VERSION and CURRENT_PROJECT_VERSION for every configuration."
)
objects.fetch(project.fetch("buildConfigurationList")).fetch("buildConfigurations").each do |identifier|
  configuration = objects.fetch(identifier)
  name = configuration.fetch("name")
  file = objects[configuration["baseConfigurationReference"]]
  check(file && file["path"] == "#{name}.xcconfig", "The project's #{name} settings must come from Config/#{name}.xcconfig.")
  check(
    File.read(File.join(root, "Config/#{name}.xcconfig")).include?('#include "Shared.xcconfig"'),
    "Config/#{name}.xcconfig must include Shared.xcconfig."
  )
  check(configuration.fetch("buildSettings").empty?, "The project's #{name} settings belong in Config, not in the project file.")
end
teams = []
%w[Cinewisp CinewispTV CinewispTopShelf CinewispWidget CinewispMac].each do |name|
  target = objects.values.find { |object| object["isa"] == "PBXNativeTarget" && object["name"] == name }
  check(target, "Missing shipping target: #{name}")
  configurations = objects.fetch(target.fetch("buildConfigurationList")).fetch("buildConfigurations")
  configurations.each do |identifier|
    configuration = objects.fetch(identifier)
    settings = configuration.fetch("buildSettings")
    label = "#{name} #{configuration.fetch('name')}"
    team = settings["DEVELOPMENT_TEAM"]
    check(team.is_a?(String) && !team.empty?, "#{label} must have a signing team.")
    check(settings["CODE_SIGN_STYLE"] == "Automatic", "#{label} must use automatic signing.")
    bundle_id = "io.github.benbaran.easyfin"
    bundle_id += ".topshelf" if name == "CinewispTopShelf"
    bundle_id += ".widget" if name == "CinewispWidget"
    check(
      settings["PRODUCT_BUNDLE_IDENTIFIER"] == bundle_id,
      "#{label} must use #{bundle_id} for the shared App Store listing."
    )
    display_name = name == "CinewispTopShelf" ? "Cinewisp Top Shelf" : "Cinewisp"
    info = plist(File.join(root, settings.fetch("INFOPLIST_FILE")))
    check(
      info["CFBundleDisplayName"] == display_name,
      "#{label} must use #{display_name} as its display name."
    )
    check(
      %w[CinewispTopShelf CinewispWidget].include?(name) || info["CFBundleName"] == display_name,
      "#{label} must use #{display_name} as its bundle name, the same on every platform."
    )
    check(
      info["CFBundleShortVersionString"] == "$(MARKETING_VERSION)" &&
        info["CFBundleVersion"] == "$(CURRENT_PROJECT_VERSION)" &&
        !settings.key?("MARKETING_VERSION") && !settings.key?("CURRENT_PROJECT_VERSION"),
      "#{label} must use the version and build number shared by the whole project."
    )
    teams << team
    entitlements = plist(File.join(root, settings.fetch("CODE_SIGN_ENTITLEMENTS")))
    if name == "CinewispMac"
      # The Mac has no widget to share with. The Mac App Store only takes sandboxed apps.
      check(
        %w[app-sandbox network.client network.server].all? { |key| entitlements["com.apple.security.#{key}"] == true },
        "#{label} must be sandboxed and allowed to reach a library."
      )
    else
      source = File.read(File.join(root, "Core/Library/TopShelfStore.swift"))
      group = source[/static let appGroupIdentifier = "([^"]+)"/, 1]
      check(group, "Cannot find the shared Top Shelf App Group identifier.")
      check(
        entitlements["com.apple.security.application-groups"] == [group],
        "#{label} App Group must match TopShelfStore."
      )
    end
    icon = { "Cinewisp" => "AppIcon", "CinewispTV" => "TVAppIcon", "CinewispMac" => "AppIcon" }[name]
    if icon
      check(settings["ASSETCATALOG_COMPILER_APPICON_NAME"] == icon, "#{label} must use #{icon}.")
    end
  end
end
check(teams.uniq.length == 1, "All shipping targets must use the same signing team.")

ios = File.join(root, "iOS/Assets.xcassets/AppIcon.appiconset")
entry = JSON.parse(File.read(File.join(ios, "Contents.json"))).fetch("images").find do |item|
  item["size"] == "1024x1024" && item["platform"] == "ios" && item["idiom"] == "universal"
end
check(entry, "Missing 1024x1024 iOS store icon.")
image(File.join(ios, entry.fetch("filename")), 1024, 1024, opaque: true)

mac = File.join(root, "Mac/Assets.xcassets/AppIcon.appiconset")
entries = JSON.parse(File.read(File.join(mac, "Contents.json"))).fetch("images")
[16, 32, 128, 256, 512].product([1, 2]).each do |size, scale|
  entry = entries.find { |item| item["idiom"] == "mac" && item["size"] == "#{size}x#{size}" && item["scale"] == "#{scale}x" }
  check(entry && entry["filename"], "Missing #{size}x#{size} Mac icon at #{scale}x.")
  image(File.join(mac, entry.fetch("filename")), size * scale, size * scale)
end

tv = File.join(root, "tvOS/Assets.xcassets/TVAppIcon.brandassets")
assets = JSON.parse(File.read(File.join(tv, "Contents.json"))).fetch("assets")
%w[400x240 1280x768].each do |size|
  entry = assets.find do |item|
    item["idiom"] == "tv" && item["role"] == "primary-app-icon" && item["size"] == size
  end
  check(entry, "Missing #{size} Apple TV icon stack.")
  stack = File.join(tv, entry.fetch("filename"))
  layers = JSON.parse(File.read(File.join(stack, "Contents.json"))).fetch("layers")
  check(!layers.empty?, "Apple TV icon stack must contain layers: #{stack}")
  pictures = []
  layers.each_with_index do |layer, index|
    imageset = File.join(stack, layer.fetch("filename"), "Content.imageset")
    images = JSON.parse(File.read(File.join(imageset, "Contents.json"))).fetch("images")
    scales = size == "400x240" ? [1, 2] : [1]
    scales.each do |scale|
      entry = images.find { |item| item["idiom"] == "tv" && item["scale"] == "#{scale}x" }
      check(entry, "Missing #{scale}x Apple TV icon layer: #{imageset}")
      width, height = size.split("x").map { |dimension| dimension.to_i * scale }
      path = File.join(imageset, entry.fetch("filename"))
      image(path, width, height, opaque: index == layers.length - 1)
      pictures << File.binread(path)
    end
  end
  check(pictures.uniq.length == pictures.length, "Apple TV icon layers must differ, or the icon looks flat: #{stack}")
end
{ "top-shelf-image" => "1920x720", "top-shelf-image-wide" => "2320x720" }.each do |role, size|
  entry = assets.find { |item| item["idiom"] == "tv" && item["role"] == role && item["size"] == size }
  check(entry, "Missing #{size} Apple TV #{role}.")
  imageset = File.join(tv, entry.fetch("filename"))
  images = JSON.parse(File.read(File.join(imageset, "Contents.json"))).fetch("images")
  [1, 2].each do |scale|
    picture = images.find { |item| item["idiom"] == "tv" && item["scale"] == "#{scale}x" }
    check(picture, "Missing #{scale}x Apple TV #{role}.")
    width, height = size.split("x").map { |dimension| dimension.to_i * scale }
    image(File.join(imageset, picture.fetch("filename")), width, height, opaque: true)
  end
end
puts "Release signing configuration, shared App Groups, and icon assets passed (not signed export)."
