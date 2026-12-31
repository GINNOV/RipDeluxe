#!/bin/bash
set -euo pipefail

PROJECT_NAME="RipDeluxe"
PROJECT_PATH="../${PROJECT_NAME}.xcodeproj"
SCHEME="RipDeluxe - Release"
CONFIGURATION="Release"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-}"
MIN_SPACE_MB=1024
BUMP_BUILD=0

usage() {
    echo "Usage: $0 [--project <path>] [--scheme <scheme>] [--configuration <config>] [--derived-data <path>] [--bump|--no-bump]"
    echo
    echo "Env vars:"
    echo "  SPARKLE_PUBLIC_KEY           Optional expected Ed25519 public key (base64)"
    echo "  SPARKLE_PRIVATE_KEY          Optional Ed25519 private key contents (base64)"
    echo "  SPARKLE_PRIVATE_KEY_PATH     Optional path to Ed25519 private key file"
    exit 1
}

while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --project) PROJECT_PATH="$2"; shift 2 ;;
        --scheme) SCHEME="$2"; shift 2 ;;
        --configuration) CONFIGURATION="$2"; shift 2 ;;
        --derived-data) DERIVED_DATA_PATH="$2"; shift 2 ;;
        --bump) BUMP_BUILD=1; shift ;;
        --no-bump) BUMP_BUILD=0; shift ;;
        -h|--help) usage ;;
        *) usage ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARCHIVE_PATH="${SCRIPT_DIR}/build/${PROJECT_NAME}.xcarchive"
EXPORT_PATH="${SCRIPT_DIR}/build"
APP_PATH="${EXPORT_PATH}/${PROJECT_NAME}.app"
README_PATH="${SCRIPT_DIR}/dmg_assets/README.md"
CHANGELOG_PATH="${SCRIPT_DIR}/../CHANGELOG.md"
BACKGROUND_IMAGE="${SCRIPT_DIR}/dmg_assets/dmg-background.png"
VOLUME_ICON="${SCRIPT_DIR}/dmg_assets/dmg-icon.icns"
DMG_DIR="${SCRIPT_DIR}/../dist"
DMG_BASE_PATH="${DMG_DIR}/${PROJECT_NAME}.dmg"
if [[ "$PROJECT_PATH" != /* ]]; then
    PROJECT_PATH="${SCRIPT_DIR}/${PROJECT_PATH}"
fi
PBXPROJ="${PROJECT_PATH}/project.pbxproj"
APPCAST_PATH="${SCRIPT_DIR}/../appcast.xml"

read_build_number() {
    python3 - "$PBXPROJ" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
match = re.search(r'CURRENT_PROJECT_VERSION = (\d+);', text)
if not match:
    sys.exit(1)
print(match.group(1))
PY
}

bump_build_number() {
    local current="$1"
    local next=$((current + 1))

    if [[ ! "$current" =~ ^[0-9]+$ ]]; then
        echo "Error: Could not parse CURRENT_PROJECT_VERSION from $PBXPROJ"
        exit 1
    fi

    python3 - "$PBXPROJ" "$current" "$next" <<'PY'
import re, sys
path, current, nxt = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, encoding="utf-8").read()
updated, count = re.subn(rf'(CURRENT_PROJECT_VERSION = ){re.escape(current)}(;)', rf'\g<1>{nxt}\g<2>', text)
if count == 0:
    sys.exit("Error: Failed to update CURRENT_PROJECT_VERSION")
open(path, "w", encoding="utf-8").write(updated)
PY
    echo "Bumped CURRENT_PROJECT_VERSION: ${current} -> ${next}"
}

find_sparkle_bin_dir() {
    local candidate=""
    if [[ -n "$DERIVED_DATA_PATH" ]]; then
        candidate="${DERIVED_DATA_PATH}/SourcePackages/artifacts/sparkle/Sparkle/bin"
        if [[ -x "${candidate}/sign_update" ]]; then
            echo "$candidate"
            return 0
        fi
    fi

    local settings_args=(-project "$PROJECT_PATH" -scheme "$SCHEME" -showBuildSettings -json)
    if [[ -n "$DERIVED_DATA_PATH" ]]; then
        settings_args+=(-derivedDataPath "$DERIVED_DATA_PATH")
    fi
    local objroot
    objroot=$(xcodebuild "${settings_args[@]}" 2>/dev/null | sed -n 's/.*"OBJROOT" : "\([^"]*\)".*/\1/p' | head -1)
    if [[ -n "$objroot" ]]; then
        local dd_root
        dd_root=$(dirname "$(dirname "$objroot")")
        candidate="${dd_root}/SourcePackages/artifacts/sparkle/Sparkle/bin"
        if [[ -x "${candidate}/sign_update" ]]; then
            echo "$candidate"
            return 0
        fi
    fi

    local match
    for match in "${HOME}/Library/Developer/Xcode/DerivedData/${PROJECT_NAME}"-*/SourcePackages/artifacts/sparkle/Sparkle/bin; do
        if [[ -x "${match}/sign_update" ]]; then
            echo "$match"
            return 0
        fi
    done

    return 1
}

for file in "$PROJECT_PATH" "$README_PATH" "$BACKGROUND_IMAGE" "$VOLUME_ICON" "${SCRIPT_DIR}/gendmg.sh" "$PBXPROJ"; do
    if [ ! -e "$file" ]; then
        echo "Error: File not found at $file"
        exit 1
    fi
done

mkdir -p "$DMG_DIR"

AVAILABLE_SPACE=$(df -Pk "$DMG_DIR" | awk 'END { print int($4 / 1024) }')
if [ "$AVAILABLE_SPACE" -lt "$MIN_SPACE_MB" ]; then
    echo "Error: Insufficient disk space. Need $MIN_SPACE_MB MB, got ${AVAILABLE_SPACE} MB."
    exit 1
fi

CURRENT_BUILD="$(read_build_number)"
if [[ "$BUMP_BUILD" -eq 1 ]]; then
    bump_build_number "$CURRENT_BUILD"
else
    echo "Keeping CURRENT_PROJECT_VERSION: ${CURRENT_BUILD}"
fi

echo "Cleaning build directory..."
rm -rf "$EXPORT_PATH"
mkdir -p "$EXPORT_PATH"

ARCHIVE_ARGS=(
    archive
    -project "$PROJECT_PATH"
    -scheme "$SCHEME"
    -configuration "$CONFIGURATION"
    -archivePath "$ARCHIVE_PATH"
    ARCHS="arm64 x86_64"
    ONLY_ACTIVE_ARCH=NO
    CODE_SIGN_IDENTITY=""
    CODE_SIGNING_REQUIRED=NO
    CODE_SIGNING_ALLOWED=NO
    -allowProvisioningUpdates
    -skipPackagePluginValidation
    -skipMacroValidation
)
if [[ -n "$DERIVED_DATA_PATH" ]]; then
    ARCHIVE_ARGS+=(-derivedDataPath "$DERIVED_DATA_PATH")
fi

echo "Archiving $SCHEME..."
xcodebuild "${ARCHIVE_ARGS[@]}"

echo "Copying .app from archive..."
cp -R "$ARCHIVE_PATH/Products/Applications/${PROJECT_NAME}.app" "$APP_PATH"

if [ ! -d "$APP_PATH" ]; then
    echo "Error: Exported app not found at $APP_PATH"
    exit 1
fi

APP_ARCHS="$(lipo -archs "$APP_PATH/Contents/MacOS/$PROJECT_NAME")"
if [[ "$APP_ARCHS" != *arm64* || "$APP_ARCHS" != *x86_64* ]]; then
    echo "Error: Expected universal app binary, got '$APP_ARCHS'"
    exit 1
fi

INFO_PLIST_PATH="${APP_PATH}/Contents/Info.plist"
APP_PUB=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$INFO_PLIST_PATH" 2>/dev/null || true)
if [[ -z "$APP_PUB" ]]; then
    echo "Error: SUPublicEDKey missing in Info.plist"
    exit 1
fi
if [[ -n "${SPARKLE_PUBLIC_KEY:-}" && "$APP_PUB" != "$SPARKLE_PUBLIC_KEY" ]]; then
    echo "Error: SUPublicEDKey does not match SPARKLE_PUBLIC_KEY"
    exit 1
fi

SPARKLE_KEY_CONTENTS="${SPARKLE_PRIVATE_KEY:-}"
if [[ -z "$SPARKLE_KEY_CONTENTS" && -n "${SPARKLE_PRIVATE_KEY_PATH:-}" ]]; then
    if [[ ! -f "$SPARKLE_PRIVATE_KEY_PATH" ]]; then
        echo "Error: SPARKLE_PRIVATE_KEY_PATH not found: $SPARKLE_PRIVATE_KEY_PATH"
        exit 1
    fi
    SPARKLE_KEY_CONTENTS="$(<"$SPARKLE_PRIVATE_KEY_PATH")"
fi

if [[ -n "$SPARKLE_KEY_CONTENTS" ]]; then
    DERIVED_PUB=$(SPARKLE_KEY_CONTENTS="$SPARKLE_KEY_CONTENTS" /usr/bin/swift - <<'SWIFT'
import CryptoKit
import Foundation
guard let encoded = ProcessInfo.processInfo.environment["SPARKLE_KEY_CONTENTS"],
      let data = Data(base64Encoded: encoded.trimmingCharacters(in: .whitespacesAndNewlines)) else { exit(2) }
let seed: Data
switch data.count {
case 32: seed = data
case 64: seed = data.prefix(32)
default: exit(3)
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
)
    if [[ "$APP_PUB" != "$DERIVED_PUB" ]]; then
        echo "Error: SUPublicEDKey does not match the provided private key"
        exit 1
    fi
fi

echo "Creating DMG..."
bash "${SCRIPT_DIR}/gendmg.sh" \
    --readme "$README_PATH" \
    --app "$APP_PATH" \
    --dmg "$DMG_BASE_PATH" \
    --background "$BACKGROUND_IMAGE" \
    --volicon "$VOLUME_ICON"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST_PATH")
BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$INFO_PLIST_PATH")
DMG_NAME="${PROJECT_NAME}-${VERSION}_${BUILD_NUMBER}.dmg"
DMG_FINAL_PATH="${DMG_DIR}/${DMG_NAME}"
ZIP_NAME="${PROJECT_NAME}-${VERSION}_${BUILD_NUMBER}.zip"
ZIP_PATH="${DMG_DIR}/${ZIP_NAME}"

if [ ! -f "$DMG_FINAL_PATH" ]; then
    echo "Error: DMG not found at $DMG_FINAL_PATH"
    exit 1
fi

echo "Creating ZIP for Sparkle..."
rm -f "$ZIP_PATH"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

SPARKLE_BIN_DIR=$(find_sparkle_bin_dir || true)
if [[ -z "$SPARKLE_BIN_DIR" ]]; then
    echo "Error: Could not locate Sparkle bin directory containing sign_update."
    exit 1
fi
SIGN_UPDATE_TOOL="${SPARKLE_BIN_DIR}/sign_update"
GENERATE_KEYS_TOOL="${SPARKLE_BIN_DIR}/generate_keys"

for tool in "$SIGN_UPDATE_TOOL" "$GENERATE_KEYS_TOOL"; do
    if [[ ! -x "$tool" ]]; then
        echo "Error: Sparkle tool not found: $tool"
        exit 1
    fi
done

if [[ -z "$SPARKLE_KEY_CONTENTS" ]]; then
    KEYCHAIN_PUB=$("$GENERATE_KEYS_TOOL" -p)
    if [[ "$APP_PUB" != "$KEYCHAIN_PUB" ]]; then
        echo "Error: SUPublicEDKey does not match the default Sparkle Keychain account"
        exit 1
    fi
fi

if [[ -n "$SPARKLE_KEY_CONTENTS" ]]; then
    RAW_SIG_OUT=$(printf '%s' "$SPARKLE_KEY_CONTENTS" | "$SIGN_UPDATE_TOOL" --ed-key-file - "$ZIP_PATH")
else
    RAW_SIG_OUT=$("$SIGN_UPDATE_TOOL" "$ZIP_PATH")
fi

SIGNATURE=$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<< "$RAW_SIG_OUT")
ZIP_SIZE=$(sed -n 's/.*length="\([^"]*\)".*/\1/p' <<< "$RAW_SIG_OUT")
SIGNATURE="${SIGNATURE:-$RAW_SIG_OUT}"
ZIP_SIZE="${ZIP_SIZE:-$(stat -f %z "$ZIP_PATH")}"

if [[ -z "$SIGNATURE" ]]; then
    echo "Error: Failed to compute Sparkle EdDSA signature for $ZIP_PATH"
    exit 1
fi

PUB_DATE=$(date -u "+%a, %d %b %Y %H:%M:%S +0000")
ENCLOSURE_URL="https://github.com/GINNOV/RipDeluxe/releases/download/v${VERSION}.${BUILD_NUMBER}/${ZIP_NAME}"

python3 - "$APPCAST_PATH" "$CHANGELOG_PATH" "$VERSION" "$BUILD_NUMBER" "$PUB_DATE" "$ENCLOSURE_URL" "$SIGNATURE" "$ZIP_SIZE" <<'PY'
import html
import re
import sys
from pathlib import Path

appcast_path, changelog_path, version, build_number, pub_date, enclosure_url, signature, zip_size = sys.argv[1:9]

def inline_md(text: str) -> str:
    out = html.escape(text, quote=False)
    out = re.sub(r"`([^`]+)`", r"<code>\1</code>", out)
    out = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", out)
    out = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", out)
    return out

def render_top_changelog_html(md_path: Path) -> str:
    if not md_path.exists():
        return f"<h4>What's New</h4>\n<ul>\n    <li>RipDeluxe {html.escape(version)} (Build {html.escape(build_number)}).</li>\n</ul>"
    lines = md_path.read_text(encoding="utf-8").splitlines()
    section_lines = []
    in_section = False
    for line in lines:
        if line.startswith("## "):
            if in_section:
                break
            in_section = True
            continue
        if in_section:
            section_lines.append(line)

    bullets = []
    for raw in section_lines:
        stripped = raw.strip()
        if not stripped:
            continue
        if raw.startswith("  - ") or raw.startswith("    - "):
            item_html = inline_md(stripped[2:].strip())
            if bullets:
                bullets[-1].append(item_html)
        elif stripped.startswith("- "):
            bullets.append([inline_md(stripped[2:].strip())])

    if not bullets:
        return f"<h4>What's New</h4>\n<ul>\n    <li>RipDeluxe {html.escape(version)} (Build {html.escape(build_number)}).</li>\n</ul>"

    parts = ["<h4>What's New</h4>", "<ul>"]
    for group in bullets:
        if len(group) == 1:
            parts.append(f"    <li>{group[0]}</li>")
        else:
            nested = "".join(f"<li>{sub}</li>" for sub in group[1:])
            parts.append(f"    <li>{group[0]}<ul>{nested}</ul></li>")
    parts.append("</ul>")
    return "\n".join(parts)

notes_html = render_top_changelog_html(Path(changelog_path))
new_item = f"""    <item>
      <title>Version {html.escape(version)} (Build {html.escape(build_number)})</title>
      <description><![CDATA[
{notes_html}
]]></description>
      <pubDate>{html.escape(pub_date)}</pubDate>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <enclosure url="{html.escape(enclosure_url)}" sparkle:version="{html.escape(build_number)}" sparkle:shortVersionString="{html.escape(version)}" sparkle:edSignature="{html.escape(signature)}" length="{html.escape(zip_size)}" type="application/octet-stream" />
    </item>"""

existing_items = []
appcast_file = Path(appcast_path)
if appcast_file.exists():
    existing_xml = appcast_file.read_text(encoding="utf-8")
    for block in re.findall(r"<item>.*?</item>", existing_xml, flags=re.S):
        m = re.search(r'sparkle:version="([^"]+)"', block)
        if m and m.group(1) == build_number:
            continue
        cleaned = re.sub(r"\s*<sparkle:releaseNotesLink>.*?</sparkle:releaseNotesLink>", "", block)
        existing_items.append("    " + cleaned.lstrip())

all_items = [new_item] + existing_items[:9]
xml_out = """<?xml version="1.0" encoding="utf-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
  <channel>
    <title>RipDeluxe Changelog</title>
""" + "\n".join(all_items) + """
  </channel>
</rss>
"""
appcast_file.write_text(xml_out, encoding="utf-8")
PY

echo "DMG created at: $DMG_FINAL_PATH"
echo "ZIP created at: $ZIP_PATH"
echo "Appcast updated at: $APPCAST_PATH"
echo "Build and packaging complete."
