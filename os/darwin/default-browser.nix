{
  lib,
  pkgs,
  username,
  ...
}:
let
  asUser =
    cmd:
    ''launchctl asuser "$(id -u -- ${lib.escapeShellArg username})" sudo --user=${lib.escapeShellArg username} -- ${cmd}'';
  defaultbrowser = lib.getExe pkgs.defaultbrowser;

  profileName = "chrome-default-browser.mobileconfig";
  profilePath = "/etc/${profileName}";
  managedChrome = "/Library/Managed Preferences/com.google.Chrome";

  payload = type: uuid: ''
    <dict>
      <key>PayloadType</key>
      <string>${type}</string>
      <key>PayloadIdentifier</key>
      <string>dev.gotha.chrome-default-browser.${type}</string>
      <key>PayloadUUID</key>
      <string>${uuid}</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
      <key>PayloadEnabled</key>
      <true/>
      <key>DefaultBrowserSettingEnabled</key>
      <false/>
    </dict>'';
in
{
  # DefaultBrowserSettingEnabled is mandatory-only, and Chrome takes anything
  # outside /Library/Managed Preferences as a recommendation and drops it, so
  # a `defaults write` cannot silence the prompt. Installing this needs a hand:
  # `profiles` lost that verb in macOS 11.
  environment.etc.${profileName}.text = ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>PayloadType</key>
      <string>Configuration</string>
      <key>PayloadIdentifier</key>
      <string>dev.gotha.chrome-default-browser</string>
      <key>PayloadUUID</key>
      <string>1C64F252-A0D2-4A13-A630-2750FE9BFCC5</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
      <key>PayloadScope</key>
      <string>System</string>
      <key>PayloadDisplayName</key>
      <string>Chrome: no default browser prompt</string>
      <key>PayloadDescription</key>
      <string>Stops Chrome and Chromium from checking whether they are the default browser.</string>
      <key>PayloadContent</key>
      <array>
      ${payload "com.google.Chrome" "14804CBA-991E-46CA-8477-ABB511970A3F"}
      ${payload "org.chromium.Chromium" "547C94E6-6A39-4D1F-8487-86215C98FD29"}
      </array>
    </dict>
    </plist>
  '';

  system.activationScripts.postActivation.text = ''
    # http(s) -> Firefox. LaunchServices keeps this per user, so it runs in the
    # user's GUI session, and only on drift: macOS puts up a confirmation
    # dialog every time anything but the browser itself sets the handler.
    defaultBrowsers=$(${asUser defaultbrowser} || true)
    if ! grep -qxF '* firefox' <<< "$defaultBrowsers"; then
      echo "setting firefox as the default browser..." >&2
      ${asUser "${defaultbrowser} firefox"} || echo "could not set firefox as the default browser" >&2
    fi

    # leftovers from when this was a CustomUserPreferences write; Chrome reports
    # them as a policy error rather than ignoring them quietly.
    for domain in com.google.Chrome org.chromium.Chromium; do
      ${asUser ''/usr/bin/defaults delete "$domain" DefaultBrowserSettingEnabled''} &>/dev/null || true
    done

    if ! /usr/bin/defaults read ${lib.escapeShellArg managedChrome} DefaultBrowserSettingEnabled &>/dev/null; then
      echo "chrome is free to ask about the default browser: open ${profilePath}, then approve it under System Settings > General > Device Management" >&2
    fi
  '';
}
