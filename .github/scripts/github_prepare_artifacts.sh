#!/bin/bash -eux
# Simple script for packing Helium macOS build artifacts on GitHub Actions

_target_cpu="${1:-x86_64}"

_root_dir="$(dirname "$(greadlink -f "$0")")"
_main_repo="$_root_dir/helium-chromium"
_src_dir="$_root_dir/build/src"

# If build finished successfully
if [ -f "$_root_dir/build_finished_$_target_cpu.log" ]; then
  # For packaging
  _helium_version=$(python3 "$_main_repo/utils/helium_version.py" --tree "$_main_repo" --platform-tree "$_root_dir" --print)

  _chromium_version=$(cat "$_main_repo/chromium_version.txt")
  _file_name="helium-breathe_${_chromium_version}-${_helium_version}_${_target_cpu}-macos.dmg"
  _hash_name="${_file_name}.hashes.md"
  _product_fullname=$(sed -n 's/^PRODUCT_FULLNAME=//p' "$_src_dir/chrome/app/theme/chromium/BRANDING")
  test -n "$_product_fullname"
  _app_name="${_product_fullname}.app"
  _app="$_src_dir/out/Default/$_app_name"
  _plist="$_app/Contents/Info.plist"

  # Sparkle must not be present in this unsigned test build.
  test -z "$(find "$_app" -name Sparkle.framework -print)"
  if /usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$_plist" >/dev/null 2>&1 ||
     /usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$_plist" >/dev/null 2>&1; then
    echo "Unexpected Sparkle plist keys" >&2
    exit 1
  fi
  xattr -cs "$_app"
  codesign --force --deep --sign - "$_app"
  codesign --verify --deep "$_app"
  _stage=$(mktemp -d "$_src_dir/out/Default/breathe-dmg.XXXXXX")
  ditto "$_app" "$_stage/$_app_name"
  ln -s /Applications "$_stage/Applications"
  hdiutil create -ov -format UDZO -volname 'Helium Breathe' \
    -srcfolder "$_stage" "$_root_dir/$_file_name"
  rm -rf "$_stage"

  cd "$_root_dir"
  echo -e "md5: \nsha1: \nsha256: " | tee ./hash_types.txt
  { md5sum "$_file_name" ; sha1sum "$_file_name" ; sha256sum "$_file_name" ; } | tee ./sums.txt

  _hash_md=$(paste ./hash_types.txt ./sums.txt | awk '{print $1 " " $2}')

  echo "file_name=$_file_name" >> $GITHUB_OUTPUT

  printf 'Hashes for the disk image `%s`: \n' "$_file_name" | tee -a ./${_hash_name}
  printf '\n```\n%s\n```\n' "$_hash_md" | tee -a ./${_hash_name}

  # Use separate folder for build product, so that it can be used as individual asset in case the release action fails
  mkdir -p release_asset
  mv "$_file_name" release_asset/

  ls -kahl release_asset/
  du -hs release_asset/
fi

if [ ! -f "$_root_dir/build_finished_$_target_cpu.log" ]; then
  gsync --file-system "$_src_dir"
  # Siso requires exact mtimes, including nanoseconds, for local outputs.
  # Explicit pax keeps the checkpoint independent of the tar default format.
  test -s "$_src_dir/out/Default/.siso_fs_state"
  test -s "$_src_dir/out/Default/.siso_deps"
  ls -la "$_src_dir/out/Default/".siso*
  tar --format pax -C build -c -f - src | zstd -vv -3 -T0 -o build_src.tar.zst
  sha256sum ./build_src.tar.zst | tee ./sums.txt
  mkdir -p upload_part_build
  mv build_src.tar.zst sums.txt upload_part_build/
fi

mkdir upload_logs
mv -vn ./*.log upload_logs/

ls -kahl upload_logs/
du -hs upload_logs/

echo "ready for upload action"
