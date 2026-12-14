# Private Mac previews

The source repository is public. Keep app archives exclusively in the private `manynames3/TonePilot-Releases` repository. Never attach a build to the source repository or commit an archive.

1. Bump the engine and app versions together, increment the build number and update the changelog. Run the tests and review app snapshots with synthetic data. Merge only after all PR checks pass.
2. From the tested revision, build a clean ad hoc preview in a fresh directory. Keep the asset name stable across releases.

   ```zsh
   set -eu
   target=manynames3/TonePilot-Releases
   test "$(gh api "repos/$target" --jq .visibility)" = private
   out=$(mktemp -d)
   TONEPILOT_SIGN_IDENTITY=- TONEPILOT_APP_PATH="$out/TonePilot.app" ./TonePilot/build.sh
   cd "$out"
   ditto -c -k --norsrc --keepParent TonePilot.app TonePilot-macOS.zip
   shasum -a 256 TonePilot-macOS.zip > TonePilot-macOS.zip.sha256
   ditto -x -k TonePilot-macOS.zip check
   codesign --verify --deep --strict check/TonePilot.app
   tag=v$(plutil -extract CFBundleShortVersionString raw check/TonePilot.app/Contents/Info.plist)
   check/TonePilot.app/Contents/MacOS/TonePilotAnalyzer --selftest
   ```

3. Verify the version, analyzer result and archive contents. Create a draft in the private repository with both files. Include the source commit, test-catalog warning and signing limitations. Download the draft assets and check them against the local checksum.
4. Publish as **Latest** in that private repository. Leave the GitHub pre-release checkbox clear so the [automatic download link](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) follows the new version. Keep “private developer preview” in the title.
5. Check that `gh api "repos/$target/releases/latest" --jq .tag_name` matches the intended version. Download the latest ZIP without specifying a tag and compare its SHA-256 with the local build. Confirm signed-out visitors cannot download it.
