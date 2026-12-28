# Testing EchoUI

Run the [build and test commands](../README.md#checks) from the repository root with Xcode selected as the developer directory. Use a fresh iOS simulator with its stock photo library and English UI. The test hosts use synthetic conversations, local stream fixtures and temporary stores. No provider account is needed.

## Release verification for 4.0.0

Tested on December 28, 2026 with Xcode 26.2 (17C52), iOS Simulator 26.2 and the shared `FrontendAI` scheme. The runs used the application code from `d3c7145` with version 4.0.0, build 2.

| Check | Result |
| --- | --- |
| Release build | Built for iPhone 17 Pro Simulator and for generic iOS arm64 with signing disabled. Verified the unsigned IPA’s archive structure, platform and version. |
| Swift Testing on iPhone 17 Pro | **446 passed, 1 skipped, 0 failed** across 82 suites. The 5 GiB restore is opt-in. The default run includes a database above the old 96 MiB decoded limit. |
| UI on iPhone 17 Pro | **15 passed**. A first attempt stopped during XCTest startup before any tests ran. |
| UI on iPhone 17 Pro Max | **23 passed, 1 failed** in the initial run. The fast profile passed all three isolated repeats. |
| TextKit stress | 4,518 layouts and 40,403 comparisons of completed lines, with zero changes in the default width and text-size matrix. |
| Markdown parser | Both versions parsed 9,740 bytes incrementally and 1,229,937 with full reparsing. Both recorded zero parses for 1,000 unchanged reads. |

**Fast-stream result.** At the default 82% message width, `testFastThreeThousandTokensPerSecond` failed two movement assertions in the initial run. The fixture delivered all 12,000 fragments and reached the bottom. The 5, 60 and variable-rate profiles passed. The fast profile then ran three more times on the same Pro Max simulator with the other simulator shut down and no changes to code or thresholds.

| Run | Largest reverse motion (limit 1.5 pt) | Largest step at 60 Hz (limit 240 pt) | Result |
| --- | ---: | ---: | --- |
| Initial | 818.15 | 407.71 | Failed |
| Isolated 1 | 0 | 169.60 | Passed |
| Isolated 2 | 0 | 169.85 | Passed |
| Isolated 3 | 0 | 172.39 | Passed |

The initial jump remains a known risk at extreme streaming rates. These measurements do not identify its cause.

These are selected UI runs. The repository has 162 UI test methods. The opt-in 5 GiB restore, all-width sweep, live provider accounts, camera capture, physical hardware and signed installation were outside this run.

## Coverage map

| Area | Expected behavior | Representative suites |
| --- | --- | --- |
| History and streams | Reopening an active story keeps the same reply. Stopping, retrying and switching alternatives preserve completed content. A failed save rolls back. | `ChatReplySessionsTests`, `ChatStreamCompletionTests`, `ChatHistoryWriterTests`, `ChatRegressionTests`, `ChatScrollRegressionUITests` |
| Stories and access | Scenario edits leave existing stories intact. Bookmarks and branches reopen the right messages. Archiving and restoring retain folder membership. Locked stories stay out of usage totals and deletion. | `StoriesTests`, `StoriesUITests`, `ChatBranchingTests`, `ChatArchiveUITests`, `PrivateUsageAndBackupTests` |
| Context | A canceled or stale summary cannot overwrite the previous one. Original excerpts, pin limits, rebuild, reset and an independent summary model respect the story and endpoint. | `ChatCompactionTests`, `ChatCompactionUITests` |
| Files, models and transport | Enforce size, format and endpoint limits. Reject invalid streams, withhold keys over HTTP, refresh the correct model catalog and filter unsupported effort levels. | `ChatAttachmentTests`, `APIEndpointBindingTests`, `APIStreamSafetyTests`, `ModelCapabilitiesTests`, `ModelCatalogRefreshTests` |
| Formatting and layout | Preserve raw Markdown through streaming and editing. Render math locally, handle unfinished delimiters, reveal spoilers and load images only on request. Check selection and scrolling. | `ChatMarkdownStreamingTests`, `ChatMarkdownImageSecurityTests`, `ChatMathRendererTests`, `ChatMathLayoutStressTests`, `ChatFormatMenuUITests`, `ChatFollowStressUITests` |
| Profiles and appearance | Persona forks keep their own prompts. Restoring a portrait changes the current image. Theme migration preserves overrides and lets users delete a theme without losing its appearance. | `PersonaOrganizationTests`, `CharacterAvatarUITests`, `ChatThemeMigrationTests`, `ChatThemeLibraryUITests` |
| Backup and recovery | Snapshot committed SQLite journal data, check archive integrity and passwords, restore files and preferences, exclude credentials and preserve verified recovery copies. | `PortableStoreSnapshotTests`, `BackupArchiveTests`, `FullBackupTests`, `StoreBackupCleanupTests`, `BackupExportUITests` |

## Reproduce the selected UI runs

The commands below build before running. For repeated runs against one build, use `build-for-testing` once and then `test-without-building` with the same scheme, build directory and simulator. Use `id=<simulator UDID>` in place of `name=…,OS=…` if several simulators share a name.

<details>
<summary>iPhone 17 Pro · 15 tests</summary>

```sh
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.2' \
  -parallel-testing-enabled NO \
  -only-testing:FrontendAIUITests/StoriesUITests/testServerAddressesAndSections \
  -only-testing:FrontendAIUITests/StoriesUITests/testMixedPhotosCycleWithoutIncludingDocuments \
  -only-testing:FrontendAIUITests/StoriesUITests/testEditMomentOpensOriginalAndProfileGallery \
  -only-testing:FrontendAIUITests/StoriesUITests/testEditStoryCoverTitleAndChooseFromSeveralScenarios \
  -only-testing:FrontendAIUITests/StoriesUITests/testSearchOpensEarlierStoryAndBookmarksMessage \
  -only-testing:FrontendAIUITests/StoriesUITests/testReplyContinuesOnHomeAndReattachesOnReturn \
  -only-testing:FrontendAIUITests/ChatCompactionUITests/testSeparateModelOriginalPinAndReset \
  -only-testing:FrontendAIUITests/ChatThemeLibraryUITests/testLegacyCharacterThemeCanBeEditedAndRemovedFromCarousel \
  -only-testing:FrontendAIUITests/PersonasUITests/testForkOpensEditorAndAppearsUnderItsParent \
  -only-testing:FrontendAIUITests/MarkdownUITests/testSavedInlineMathActivatesSelectionWithoutMovingTable \
  -only-testing:FrontendAIUITests/CharacterProfileUITests/testEffortSliderSavesAcrossProfileVisits \
  -only-testing:FrontendAIUITests/CharacterProfileUITests/testHistoryRendersMarkdownAndOpensFormattedConversation \
  -only-testing:FrontendAIUITests/SettingsCustomizationUITests/testGlobalMarkdownInstructionsPersistAcrossLaunches \
  -only-testing:FrontendAIUITests/ChatControlsUITests/testMenuUsesLargeRowsAndPreservesFocusedDraft \
  -only-testing:FrontendAIUITests/ChatFormatMenuUITests/testFormatTogglesOnTypedTextNextToAttachments
```

</details>

<details>
<summary>iPhone 17 Pro Max · 24 tests</summary>

```sh
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.2' \
  -parallel-testing-enabled NO \
  -only-testing:FrontendAIUITests/BackupExportUITests \
  -only-testing:FrontendAIUITests/CharacterAvatarUITests/testPullToExpandSwipeRestoreAndDelete \
  -only-testing:FrontendAIUITests/ChatArchiveUITests/testArchivingAndRestoringChatPreservesItsFolderMembership \
  -only-testing:FrontendAIUITests/ChatCompactionUITests/testAutomaticCompactionFromProfile \
  -only-testing:FrontendAIUITests/ChatCompactionUITests/testCancelledCompactionDoesNotReplaceTheContext \
  -only-testing:FrontendAIUITests/ChatCompactionUITests/testRebuildRestoresOmittedTextAndAnExplicitReferenceRecallsItOnce \
  -only-testing:FrontendAIUITests/ChatBranchingUITests/testCreatingBranchShowsDividerAndOpensOriginalChat \
  -only-testing:FrontendAIUITests/ChatScrollRegressionUITests/testSwitchingBetweenLongAndShortResponsesKeepsTheResponseVisible \
  -only-testing:FrontendAIUITests/ChatScrollRegressionUITests/testSendWhileReadingHistoryKeepsTheReadingPosition \
  -only-testing:FrontendAIUITests/ChatFollowStressUITests \
  -only-testing:FrontendAIUITests/StoriesUITests/testCardDesigns \
  -only-testing:FrontendAIUITests/StoriesUITests/testPhotoOnlySendAndGallery \
  -only-testing:FrontendAIUITests/StoriesUITests/testCreateAndReopenScenario \
  -only-testing:FrontendAIUITests/StoriesUITests/testServerPreview \
  -only-testing:FrontendAIUITests/ChatFormatMenuUITests/testSpoilerFromSelectionHidesOnlyTheSelectedWordAfterSending \
  -only-testing:FrontendAIUITests/ChatThemeWallpaperUITests \
  -only-testing:FrontendAIUITests/ChatSnowfallUITests \
  -only-testing:FrontendAIUITests/SettingsCustomizationUITests/testHomeStatusStylesAndSavedSelection
```

</details>

To inspect screenshots, add `-resultBundlePath build/UI.xcresult` to a test run. Create the parent directory first and choose an unused bundle path each time.

```sh
xcrun xcresulttool get test-results summary --path build/UI.xcresult
xcrun xcresulttool export attachments --path build/UI.xcresult --output-path build/UI-attachments
```

The exported manifest pairs human-readable capture names with PNG filenames. Review every screenshot before including it in documentation. The [README gallery](../README.md#screenshots) uses the Stories, Personas, Compact Context, formatting and theme fixtures. The Home image uses the first [offline demo](../README.md#offline-demo).

## Larger and timing-sensitive checks

**Large restore.** Allow at least 20 GiB of free space. The opt-in test in this suite creates a synthetic SQLite database with 5,120 large messages, encrypts and imports the full backup, schedules a restore, then checks the message count and the last message’s size.

```sh
TEST_RUNNER_RUN_LARGE_BACKUP_TEST=1 xcodebuild test \
  -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.2' \
  -parallel-testing-enabled NO \
  -only-testing:FrontendAITests/PortableStoreFileBackupTests
```

**Scrolling.** Use a single simulator and keep other workloads idle. The fixture sends synthetic fragments at 5, 60 and 3,000 per second and at a variable rate. Inspect the `Chat follow` metrics for reverse movement, maximum step at 60 Hz, line drift, bottom gap and manual reading position. Check intermediate frames as well as the final position. Add `-test-iterations 3` to repeat the run three times.

```sh
TEST_RUNNER_CHAT_TEST_WIDTH=82 xcodebuild test \
  -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.2' \
  -parallel-testing-enabled NO \
  -only-testing:FrontendAIUITests/ChatFollowStressUITests/testFastThreeThousandTokensPerSecond
```

See [Markdown validation](Markdown.md#validation) for the 45–100% width sweep, full-width mode, large text and manual drag tests.

**Parser benchmark.** Follow the [optimized Swift compiler command](Markdown.md#parser-benchmark) for the checkout being measured. The script starts with 200 paragraphs, appends 100 updates and rereads the unchanged result 1,000 times. Three alternating macOS runs per version gave median incremental times of **43.5 ms** for v3.3.0 and **46.5 ms** for 4.0.0. This small sample measures parsing alone. It does not establish a general speedup or predict iPhone frame rates.

## Manual checks with throwaway data

1. **Upgrade and isolation.** In a test store, create a character, a persona, a folder and an archived story. After an upgrade, check the selected story, image, theme and persona. Lock a folder named Private and verify that search, usage and ordinary folders omit its chats.
2. **Long conversation.** Start the long-story demo, send `/compact Keep the warning`, pin the warning and ask for it again. Reset context and confirm the original message and its bookmark are still present.
3. **Attachments.** In the Stories demo, open the photo stack and the text file separately. Switch to the Text only model, check that the attachment button disappears and confirm the earlier attachments still open locally.
4. **Recovery.** Use a separate disposable store. Export a full encrypted backup, test a wrong password, import with the correct password and restore on relaunch. Check drafts, wallpapers and the previous recovery copy. Verify that credentials must be supplied separately on a fresh installation.
5. **Packaging.** Check the app version and platform in the built Info.plist. Inspect staged paths with `git diff --cached --name-status` and confirm that `git ls-files -ci --exclude-standard` prints nothing. Keep IPA files, test bundles, databases, exports, credentials and local instructions outside the Git archive.
