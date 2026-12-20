#!/usr/bin/env bash
# Local private Android build. Never supply secrets as command-line arguments.
set +x
set -euo pipefail
umask 077
fail() { printf '%s\n' "$1" >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
mode=${1:-check}
variant=${2:-debug}
[[ "$mode" == check || "$mode" == build ]] || fail 'Usage: bash tools/build-local-android.sh check|build debug|standalone'
[[ "$variant" == debug || "$variant" == standalone ]] || fail 'Expected debug or standalone.'
abi=${ARIGRAM_ANDROID_ABI:-universal}
case "$abi" in universal|arm64-v8a|armeabi-v7a|x86|x86_64) ;; *) fail 'Invalid ABI';; esac
if [[ ${ARIGRAM_ANDROID_ARM64_ONLY:-} == 1 ]]; then
  [[ -z ${ARIGRAM_ANDROID_ABI:-} || $abi == arm64-v8a ]] || fail 'Conflicting ABI'
  abi=arm64-v8a
fi
export ARIGRAM_ANDROID_ABI="$abi"
for tool in git java javac python3 sha256sum; do
  command -v "$tool" >/dev/null || fail "Missing tool: $tool"
done
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
[[ -n "$sdk" && -d "$sdk" ]] || fail 'Set ANDROID_HOME to the installed Android SDK.'
export ANDROID_HOME="$sdk" ANDROID_SDK_ROOT="$sdk"
for path in platforms/android-36/android.jar build-tools/35.0.0/aapt2 build-tools/36.0.0/aapt2 build-tools/36.0.0/apksigner build-tools/36.0.0/zipalign ndk/27.2.12479018/source.properties cmake/3.22.1/bin/cmake; do
  [[ -f "$sdk/$path" ]] || fail "Missing SDK component: $path"
done
missing=()
for name in ARIGRAM_TELEGRAM_API_ID ARIGRAM_TELEGRAM_API_HASH; do
  [[ -n ${!name:-} ]] || missing+=("$name")
done
if (( ${#missing[@]} )); then
  fail "Missing client parameters: ${missing[*]}. Supply privately or use Settings → Secrets and variables → Actions."
fi
[[ $ARIGRAM_TELEGRAM_API_ID =~ ^[1-9][0-9]{0,9}$ && $ARIGRAM_TELEGRAM_API_ID -le 2147483647 &&
   $ARIGRAM_TELEGRAM_API_HASH =~ ^[[:xdigit:]]{32}$ && ! $ARIGRAM_TELEGRAM_API_HASH =~ ^0{32}$ ]] ||
  fail 'Configure registered Telegram API ID and hash in a private environment.'
if [[ "$variant" == standalone ]]; then
  [[ ${ARIGRAM_SERVICE_ORIGIN:-} =~ ^https://[A-Za-z0-9][A-Za-z0-9.-]*$ ]] || fail 'Configure trusted HTTPS service origin.'
  [[ ${ARIGRAM_ANDROID_KEYSTORE:-} = /* && -f ${ARIGRAM_ANDROID_KEYSTORE:-} ]] || fail 'Set an absolute path to the existing owner release keystore.'
  [[ -n ${ARIGRAM_ANDROID_RELEASE_STORE_PASSWORD:-} && -n ${ARIGRAM_ANDROID_RELEASE_KEY_ALIAS:-} && -n ${ARIGRAM_ANDROID_RELEASE_KEY_PASSWORD:-} ]] || fail 'Configure owner signing credentials privately.'
  task=assembleAfatStandalone
else
  [[ ${ARIGRAM_ANDROID_TEST_KEYSTORE:-} = /* && -f ${ARIGRAM_ANDROID_TEST_KEYSTORE:-} ]] || fail 'Set an absolute path to the existing compatible debug keystore.'
  task=assembleAfatDebug
fi
printf 'Configuration present; credentials and signing identity have not been independently verified.\n'
[[ "$mode" == build ]] || exit 0
# Record exactly the committed patch sources used by this build.
git -C "$root" diff --quiet && git -C "$root" diff --cached --quiet || fail 'Commit tracked source changes before building.'
project_commit=$(git -C "$root" rev-parse HEAD)
# A fresh directory avoids modifying an existing upstream checkout.
work=$(mktemp -d "${TMPDIR:-/tmp}/arigram-local.XXXXXXXX")
printf 'Private build directory: %s\n' "$work"
(
  unset ARIGRAM_TELEGRAM_API_ID ARIGRAM_TELEGRAM_API_HASH ARIGRAM_ANDROID_RELEASE_STORE_PASSWORD \
    ARIGRAM_ANDROID_RELEASE_KEY_PASSWORD ARIGRAM_ANDROID_RELEASE_KEY_ALIAS ARIGRAM_ANDROID_KEYSTORE
  bash "$root/checkout-upstream.sh" "$work/upstream" --submodules
)
(
  cd "$work/upstream"
  # Pin the distribution selected by the locked Telegram Gradle wrapper.
  printf '%s\n' '33ad4583fd7ee156f533778736fa1b4940bd83b433934d1cc4e9f608e99a6a89  gradle/wrapper/gradle-wrapper.jar' | sha256sum -c -
  printf '\ndistributionSha256Sum=20f1b1176237254a6fc204d8434196fa11a4cfb387567519c61556e8710aed78\n' >>gradle/wrapper/gradle-wrapper.properties
  unset ARIGRAM_ANDROID_PILOT ARIGRAM_ANDROID_ARM64_ONLY ARIGRAM_ENABLE_FIREBASE
  bash gradlew --no-daemon --max-workers=2 ":TMessagesProj_AppStandalone:$task"
)
apk="$work/upstream/TMessagesProj_AppStandalone/build/outputs/apk/afat/$variant/app.apk"
if [[ ! -f "$apk" ]]; then
  apk="$work/upstream/TMessagesProj_AppStandalone/build/intermediates/apk/afat/$variant/app.apk"
fi
[[ -f "$apk" ]] || fail 'Expected APK not produced.'
stage=$(mktemp -d "$work/.artifacts.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
artifact="AriGram-Android-$abi-$variant.apk"
cp -- "$apk" "$stage/$artifact"
python3 "$root/tests/verify-apk.py" "$work/upstream" "$stage/$artifact" \
  --build-tools "$sdk/build-tools/36.0.0" --variant "$variant" --abi "$abi" \
  --project-commit "$project_commit" \
  --api-parameters workflow-configured --fcm false \
  --service-origin "$([[ -n ${ARIGRAM_SERVICE_ORIGIN:-} ]] && echo true || echo false)" > "$stage/manifest.json"
git -C "$root" diff --quiet && git -C "$root" diff --cached --quiet && [[ $(git -C "$root" rev-parse HEAD) == "$project_commit" ]] || fail 'Source changed during build; retry from a committed revision.'
# Contains the patch set and pinned upstream lock, not the downloaded upstream tree.
git -C "$root" archive --format=zip --output="$stage/AriGram-Android-patch-sources.zip" "$project_commit"
(cd "$stage" && sha256sum "$artifact" manifest.json AriGram-Android-patch-sources.zip > SHA256SUMS)
mv -- "$stage" "$work/artifacts"
trap - EXIT
if [[ ${GITHUB_ACTIONS:-} == true && -n ${GITHUB_OUTPUT:-} ]]; then
  printf 'directory=%s\n' "$work/artifacts" >> "$GITHUB_OUTPUT"
fi
printf 'Verified candidate (physical-device tests still required): %s\n' "$work/artifacts"
