# Private Mac previews

The source repository is public. Keep app archives exclusively in the private `manynames3/TonePilot-Releases` repository. Never attach a build to the source repository or commit an archive.

1. Bump the engine and app versions together, increment the build number and update the changelog. Run the tests and review app snapshots with synthetic data. Merge only after all PR checks pass.
2. Use a fresh output directory on a Mac with full Xcode, a signed-in developer account and Developer ID distribution access. Set `TEAM_ID` and `DEV_IDENTITY` locally for the intended team. Use the SHA-1 identifier of a valid Apple Development identity from `security find-identity -v -p codesigning`. The following prepares the app archive for Xcode’s automatic Developer ID distribution workflow.

   ```zsh
   set -eu
   target=manynames3/TonePilot-Releases
   test "$(gh api "repos/$target" --jq .visibility)" = private
   out=$(mktemp -d)
   archive="$out/TonePilot.xcarchive"
   app="$archive/Products/Applications/TonePilot.app"
   TONEPILOT_SIGN_IDENTITY="${DEV_IDENTITY:?}" TONEPILOT_APP_PATH="$app" ./TonePilot/build.sh
   codesign -dvv "$app" 2>&1 | grep -Fx "TeamIdentifier=${TEAM_ID:?}"
   version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
   build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
   tag="v$version"
   python3 - "$archive" "$TEAM_ID" "$version" "$build" <<'PY'
   import datetime, pathlib, plistlib, sys
   root, team, version, build = sys.argv[1:]
   archive = pathlib.Path(root)
   properties = dict(ApplicationPath="Applications/TonePilot.app", Architectures=["arm64"],
                     CFBundleIdentifier="app.tonepilot.mac", CFBundleShortVersionString=version,
                     CFBundleVersion=build, SigningIdentity="Apple Development", Team=team,
                     IconPaths=["Applications/TonePilot.app/Contents/Resources/TonePilot.icns"])
   now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
   info = dict(ArchiveVersion=2, CreationDate=now, Name="TonePilot", SchemeName="TonePilot",
               ApplicationProperties=properties)
   (archive/"Info.plist").write_bytes(plistlib.dumps(info))
   options = dict(method="developer-id", signingStyle="automatic", teamID=team,
                  destination="upload", stripSwiftSymbols=False)
   (archive.parent/"Options.plist").write_bytes(plistlib.dumps(options))
   PY
   xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$out/Options.plist" \
     -exportPath "$out/upload" -allowProvisioningUpdates
   ```

   After Apple accepts the submission, export the notarized app. If it is still processing, retry only the export. Keep the original archive until the ticket has been verified. With a local Developer ID identity and notary profile, [the alternative procedure](VALIDATION.md#g5--distribution) can produce the same input for packaging.

   ```zsh
   xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$out/approved"
   approved="$out/approved/TonePilot.app"
   xcrun stapler validate "$approved" || xcrun stapler staple "$approved"
   TEAM_ID="$TEAM_ID" ./TonePilot/package-preview.sh "$approved" "$out/download"
   ```

3. Confirm the publisher, version and archive contents. Use only the ZIP and checksum in `$out/download`. Create a draft in the private repository with both files, source commit and test-catalog warning. Download the draft assets and compare them with the local package.
4. Publish as **Latest** in that private repository. Leave the GitHub pre-release checkbox clear so the [automatic download link](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) follows the new version. Keep “private developer preview” in the title.
5. Check that `gh api "repos/$target/releases/latest" --jq .tag_name` matches the intended version. Download the latest ZIP without specifying a tag and compare its SHA-256 with the local build. Confirm signed-out visitors cannot download it.
