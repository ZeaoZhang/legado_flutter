#!/usr/bin/env bash
# App Store only. Other release builds do not enable the store channel.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf '商店发行失败：%s\n' "$*" >&2; exit 1; }

# Stdout is reserved for the single validated artifact path (Fastlane).
args=(--dart-define=LEGADO_STORE_RELEASE=true)
for key in LEGADO_BUNDLE_ID LEGADO_PRO_PRODUCT_ID LEGADO_STORE_PUBLISHER \
           LEGADO_STORE_URL LEGADO_SUPPORT_URL LEGADO_PRIVACY_POLICY_URL \
           LEGADO_ICLOUD_CONTAINER_ID; do
  if [[ -z ${!key:-} ]]; then
    echo "缺少发行配置：$key" >&2
    exit 1
  fi
  args+=("--dart-define=$key=${!key}")
done
command -v python3 >/dev/null || fail '请安装 Python 3 后重试。'

export FLUTTER_XCODE_LEGADO_BUNDLE_ID="$LEGADO_BUNDLE_ID"
export FLUTTER_XCODE_LEGADO_PRO_PRODUCT_ID="$LEGADO_PRO_PRODUCT_ID"
export FLUTTER_XCODE_LEGADO_DISTRIBUTION=app-store
export FLUTTER_XCODE_LEGADO_ICLOUD_CONTAINER_ID="$LEGADO_ICLOUD_CONTAINER_ID"

out="$PWD/build/ios/store-validated"
mkdir -p "$out"
lock="$out/.build-lock"
mkdir "$lock" || fail '已有商店构建在运行；若上次构建被强制终止，请确认没有构建进程后移除 .build-lock。'
stage=''
cleanup() {
  if [[ -n $stage ]]; then rm -rf "$stage"; fi
  rmdir "$lock"
}
trap cleanup EXIT
stage=$(mktemp -d "$out/.work.XXXXXXXX")
flutter test --no-pub "${args[@]}" --dart-define=LEGADO_VALIDATE_STORE_RELEASE=true test/unit/store_release_test.dart >&2 \
  || fail '请先运行 flutter pub get --enforce-lockfile，再按测试输出修正发行配置。'
touch "$stage/start"
flutter build ipa --no-pub --release --export-method=app-store "${args[@]}" >&2 \
  || fail '请检查 Xcode 的团队、签名证书和 App Store 描述文件。'

# Flutter can return success when Archive succeeds but IPA export fails.
shopt -s nullglob
packages=(build/ios/ipa/*.ipa)
if [[ ${#packages[@]} -ne 1 || ! ${packages[0]:-} -nt "$stage/start" ]]; then
  fail '未找到唯一且本次生成的 IPA，请检查导出和签名设置；移走旧 IPA 后重试。'
fi

# Take a private snapshot before verifying. Publish these exact bytes only on success.
/bin/cp "${packages[0]}" "$stage/Legado.ipa"
/usr/bin/ditto -x -k "$stage/Legado.ipa" "$stage/unpacked" \
  || fail '无法解开 IPA，请重新导出。'
apps=("$stage/unpacked/Payload/"*.app)
[[ ${#apps[@]} -eq 1 && -d ${apps[0]:-} ]] || fail 'IPA Payload 必须包含唯一主应用，请重新导出。'
app=${apps[0]}
/usr/bin/codesign --verify --deep --strict "$app" \
  && /usr/bin/codesign --verify -R='anchor apple generic' "$app" \
  || fail 'IPA 签名未通过验证，请使用 Apple Distribution 证书重新导出。'
/usr/bin/codesign --display --entitlements - --xml "$app" > "$stage/signed.plist" \
  || fail '无法读取已签名的 entitlements，请检查归档和导出签名。'
/usr/bin/codesign --display --extract-certificates "$stage/signer" "$app" \
  || fail '无法提取 IPA 签名证书，请重新导出。'

# `security cms -D` can decode even when signer verification fails. Verify
# the CMS against Apple roots and check the role of its signing certificate.
/usr/bin/security find-certificate -a -c 'Apple Root CA' -p /System/Library/Keychains/SystemRootCertificates.keychain > "$stage/roots.pem" \
  || fail '无法获取 macOS 的 Apple 根证书，请检查系统证书库。'
mkdir "$stage/empty-ca"
/usr/bin/openssl smime -verify -binary -inform DER -purpose any -CAfile "$stage/roots.pem" \
  -CApath "$stage/empty-ca" -in "$app/embedded.mobileprovision" \
  -signer "$stage/profile-signer.pem" -out "$stage/profile.plist" \
  || fail 'embedded.mobileprovision 缺失或签名无效；请从 Apple Developer 重新生成 App Store 描述文件并导出。'
[[ $(grep -c '^-----BEGIN CERTIFICATE-----$' "$stage/profile-signer.pem") == 1 ]] \
  || fail '无法确认唯一的 Apple 描述文件签名证书，请重新生成描述文件。'
/usr/bin/openssl x509 -in "$stage/profile-signer.pem" -noout -subject -issuer -nameopt RFC2253 > "$stage/profile-identity" \
  || fail '无法读取描述文件签名证书，请重新生成描述文件。'
/usr/bin/grep -Eq '^subject= *([^,]+,)*CN=Apple iPhone OS Provisioning Profile Signing(,|$)' "$stage/profile-identity" && \
  /usr/bin/grep -Eq '^issuer= *([^,]+,)*CN=Apple iPhone Certification Authority(,|$)' "$stage/profile-identity" \
  || fail '描述文件不是由 Apple iPhone Provisioning Profile Signing 签发，请重新生成描述文件。'

/bin/cp "$app/Info.plist" "$stage/Info.plist"
python3 tool/check_store_ipa.py "$stage" "$LEGADO_BUNDLE_ID" "$LEGADO_PRO_PRODUCT_ID" "$LEGADO_ICLOUD_CONTAINER_ID"

destination=$(mktemp -d "$out/release.XXXXXXXX")
/usr/bin/shasum -a 256 < "$stage/Legado.ipa" > "$destination/Legado.sha256"
/bin/mv "$stage/Legado.ipa" "$destination/Legado.ipa"
printf '商店包签名和配置检查通过：%s\n' "$destination/Legado.ipa" >&2
printf '%s\n' "$destination/Legado.ipa"
