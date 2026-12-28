<p align="center">
  <img src="FrontendAI/Resources/Assets.xcassets/AppIconPreview.imageset/app-icon-preview.png" width="104" alt="EchoUI icon">
</p>

<h1 align="center">EchoUI for iOS</h1>

<p align="center">
  A native iPhone client for character conversations with OpenRouter and OpenAI-compatible servers.
</p>

<p align="center">
  <a href="#get-started">Get started</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#checks">Checks</a> ·
  <a href="Documentation/Releases/4.0.0.md">What changed in 4.0.0</a>
</p>

Create a character once and start several stories with different greetings and instructions. Branch at a reply, bookmark the exact version you liked, or bring a passage back into a long conversation by its message number.

EchoUI stores conversations in SwiftData on your iPhone. You choose the server that receives the prompt, conversation context and supported attachments. Bring your own model access and any required provider credits. You can also use a compatible server you run yourself.

[Characters and stories](#characters-personas-and-stories) · [Chat](#chat) · [Attachments](#photos-and-documents) · [Context](#compact-context) · [Servers](#servers-and-models) · [Appearance](#appearance-and-activity) · [Backups](#backups-and-recovery)

## Screenshots

| Home | Attachments | Compact Context | Chat themes |
| :---: | :---: | :---: | :---: |
| [<img src="Documentation/Screenshots/home.png" width="205" alt="Two saved moments above Mira, Yuki and Swift Mentor">](Documentation/Screenshots/home.png) | [<img src="Documentation/Screenshots/attachments.png" width="205" alt="Three photos, a text file and a caption in one message">](Documentation/Screenshots/attachments.png) | [<img src="Documentation/Screenshots/compact-context.png" width="205" alt="Mira’s story summary and its estimated token usage">](Documentation/Screenshots/compact-context.png) | [<img src="Documentation/Screenshots/themes.png" width="205" alt="Character theme carousel and live message preview">](Documentation/Screenshots/themes.png) |

<details>
<summary>More screenshots of stories, profiles, personas, chat and servers</summary>

| Scenarios | Character profile | Moment editor | Personas |
| :---: | :---: | :---: | :---: |
| [<img src="Documentation/Screenshots/scenarios.png" width="205" alt="New Chat offers Night train, The island and Standard Chat">](Documentation/Screenshots/scenarios.png) | [<img src="Documentation/Screenshots/profile.png" width="205" alt="Mira’s portrait, token estimate, bookmark and current story photos">](Documentation/Screenshots/profile.png) | [<img src="Documentation/Screenshots/moment.png" width="205" alt="Bookmarks with a Lagoon background, font and wave controls">](Documentation/Screenshots/moment.png) | [<img src="Documentation/Screenshots/personas.png" width="205" alt="Writer Fork underneath the original Writer persona">](Documentation/Screenshots/personas.png) |

| Text formatting | Live reply | Story search | API servers |
| :---: | :---: | :---: | :---: |
| [<img src="Documentation/Screenshots/format.png" width="205" alt="Native Format menu for selected draft text">](Documentation/Screenshots/format.png) | [<img src="Documentation/Screenshots/thinking.png" width="205" alt="Yuki is thinking while a reply is in progress">](Documentation/Screenshots/thinking.png) | [<img src="Documentation/Screenshots/search.png" width="205" alt="The word compass highlighted in a search result">](Documentation/Screenshots/search.png) | [<img src="Documentation/Screenshots/servers.png" width="205" alt="OpenRouter, a self-hosted server and a gateway grouped by address">](Documentation/Screenshots/servers.png) |

</details>

These are iOS 26.2 Simulator captures with sample characters, local replies and demonstration servers. Tap an image to see the full screen.

## Get started

1. [Build EchoUI](#build-from-source) and open **Main Menu → Settings → Manage API Servers → Add API Server**.
2. Name the server, choose its API type and enter its base URL. Put the key in **API Key** if your provider requires one.
3. Load or search the model list, choose a model, then tap **Save** and **Set Active**. Check the address and the selected model on the server card.
4. On Home, tap **Add Character** or **Main Menu → New Character**. Add a photo, a name of up to 24 characters and a description of how the character should respond. A greeting is optional.
5. Open the character and send a message. Tap the chat header to see **History**, the current model, persona, context estimate, bookmarks and appearance settings.

| API type | Example base URL | What EchoUI uses |
| --- | --- | --- |
| OpenAI | `https://api.openai.com` | OpenAI-compatible `/v1/chat/completions` and `/v1/models` |
| OpenAI | `https://chat.example.com/v1` | Your compatible endpoint. EchoUI normalizes the trailing `/v1` and can read llama.cpp model properties from `/props`. |
| OpenRouter | `https://openrouter.ai` | `/api/v1/chat/completions`, searchable model catalog and optional balance display |

Replace `chat.example.com` with your own host. For a first look without a server or credentials, use the [offline demo](#offline-demo).

## Characters, personas and stories

A **character** defines who replies. A **persona** describes your role. A **story** is one saved conversation with a character. A **scenario** supplies the starting conditions for a new story.

| Task | Where to do it |
| --- | --- |
| Change a character | Swipe left on Home and choose **Edit**. Edit the description, greeting, photo and scenarios. **Delete** removes the character and its saved stories. Each scenario can have a title, cover, opening message and its own instructions. |
| Restore a portrait | Tap the portrait or pull down at the top of the profile. Swipe through earlier photos, tap to view one full screen and choose **Make Current**. Deleting the current photo falls back to the previous photo or the default icon. |
| Choose your role | **Main Menu → Personas** lets you create a persona, edit its prompt, add a photo, select it or delete it. **No persona** clears the default. Override it for one story from the character profile. |
| Try a variation | Fork a persona to edit a copy under the original. Expand or collapse the tree. Deleting a parent keeps its forks. |
| Start another story | Tap **New Chat**. If the character has scenarios, choose one or **Standard Chat**. Choose a persona if prompted. EchoUI copies the scenario into the new story, so later scenario edits leave existing stories intact. |
| Find an earlier exchange | Open **History** for dated previews, message counts and branches. Swipe right on a story to edit its title and cover or left to delete. EchoUI remembers the last story you opened for each character. |
| Explore another ending | Hold an assistant reply and choose **Branch to New Chat**. The branch copies the conversation through that reply, including variants and attachments. Use the branch divider to return to the original. Deleting the original keeps the branch. |

### Home, search and bookmarks

- **Folders.** Create colored tabs under **Settings → Chat Folders**. Swipe left on a character to assign it to one or more folders. Swipe right to pin it in the current folder. Unpinned chats follow recent activity. A folder can hide its members from **All Chats**.
- **Archive.** Swipe right and choose **Archive** to put away a character and its stories. Pull down on the chat list or open **Main Menu → Archived Chats**. **Restore from Archive** brings back folder membership and pins.
- **Private.** Name a folder `Private` to require biometric authentication. The lock icon alone is decorative. Renaming the folder removes protection. Leaving the private area or putting the app in the background locks it and stops private streams. Locked chats stay out of ordinary lists, search, moments and usage summaries.
- **Search Stories.** Search across regular folders and archived conversations by character, story title, message, reply variant or attachment name. Open a match to jump to the exchange. Unlock **Private** to search its stories separately. Search does not index document contents.
- **Moments.** Hold a message and choose **Bookmark**. Expand **Bookmarks** in the profile to see saved messages across that character’s stories. Tap a card to return to the saved variant. **Customize Card** changes the palette, font, photo and waves. **Settings → Moments on Home** toggles the carousel.

## Chat

- **Write.** Text drafts are saved per character. Expand the composer to work on a long message. Select text and use **Format** for bold, italic, strikethrough, code or spoilers. Choose a checked style again to remove it. Hold a sent message to copy, edit or delete it. **Select** lets you delete several at once.
- **Follow a reply.** Text appears as it arrives. Scroll up to pause automatic following and use the down arrow to catch up. Return to Home to see which character is typing, then reopen the story to continue reading the same stream. This works while navigating inside EchoUI. iOS may suspend the app in the background.
- **Control generation.** Stop a stream, retry a failed request or regenerate a reply and browse the saved alternatives. When the last message is yours, an empty composer offers **Generate response** without sending the message twice. Tap the thinking label to inspect reasoning if the provider returns it. The app keeps recent thinking panels in memory only.
- **Notifications.** Tap the count to expand stacked confirmations. Swipe a card up to dismiss it. Collapsed confirmations fade after three seconds. Errors stay visible until dismissed.

### Markdown and math

Replies and reasoning support headings, emphasis, lists, tasks, quotes, rules, tables, links, images and copyable code blocks. Tap a spoiler to reveal it. **Settings → Markdown Instructions** adds formatting guidance to future requests across all chats. Rendering works with this switch off.

Use `$x_i^2$` or `\(x_i^2\)` inline and `$$\frac{a}{b}$$` or `\[\frac{a}{b}\]` for display math. EchoUI draws a subset of LaTeX locally, including scripts, radicals, fractions, matrices and aligned equations. Scroll wide expressions horizontally or copy the source. Unsupported syntax falls back to text. See [Markdown support, limits and performance](Documentation/Markdown.md).

Links ask for confirmation. Hold one to inspect or copy the URL. Remote images load only when you tap **Load image** for the displayed host. The renderer restricts downloads to HTTPS, blocks redirects and limits each response to 16 MiB.

### Photos and documents

Tap **+** and choose **Files**. The menu appears when the selected model advertises image or file input. Models with image input also offer **Camera** and **Photos**. Camera capture needs an available camera and permission. Preview photos, check document names and sizes, remove unwanted items and send with or without a caption.

| Input | Limits and behavior |
| --- | --- |
| One request | Up to **4 items**, **12 MiB** combined and **8 MiB** per prepared file |
| Photos | Up to 40 MiB before preparation. Converted to JPEG with a longest side of at most 2,048 pixels. |
| PDF | Requires document support and a readable, unlocked PDF |
| Text | Up to 256 KiB per UTF-8 file. Plain text, Markdown, JSON, CSV and source files are sent as text. |

Swipe a photo stack to cycle through it. Tap a photo to open it full screen and pinch to zoom. The last viewed photo stays on top when you return. Tap a sent document to read it separately. **Photos in This Chat** collects photos from the current story.

Recent attachments can travel with follow-up requests within the same limits, newest first. Changing the server, its address or trust configuration prevents automatic reuse there. Attach a file again to share it with the new endpoint. **Ordinary conversation text can still go to the active server.**

## Compact Context

EchoUI normally sends up to 300 recent messages plus the system prompt and opening greeting. To keep earlier details in a long story, open **Character profile → Chat settings → Compact Context**. Alternatively, send `/compact` without attachments. A focus is optional.

```text
/compact Keep the dates of the lighthouse signals and the clues we have not followed yet.
```

Review the plan and tap **Compact now**. The command stays out of the story. The summary model receives older visible text, excluding file bodies, photos and separate reasoning panels. It defaults to the chat model. You can select a different model on the same server without changing who replies. Long stories may require several billable requests.

- **Auto-compact** is off by default for each story. When enabled it runs before a reply at roughly 75% of the reported context window or 300 uncompressed messages. EchoUI assumes 8,192 tokens if the window is unknown. The estimate includes turn overhead. Media and the provider’s tokenizer can change actual usage.
- **Original messages** lets you search the archived text. Mention `#12` to request an excerpt once or pin up to four originals within the displayed token budget. EchoUI also looks for related passages locally. Check important details against the originals.
- **Rebuild from originals** rereads the archived text. Normal updates build on previous notes. The system prompt, opening greeting and recent exchanges stay intact. A failed or canceled run leaves the previous context in place. Editing summarized messages invalidates stale notes.
- **Reset context** clears the summary, pins and compaction preferences. Story messages, attachments and bookmarks remain. Each saved context belongs to a story and endpoint. Switch back to the original endpoint to use it again.

[How compaction, retrieval and request construction work](Documentation/ChatCompaction.md) is available in Russian.

## Servers and models

**Manage API Servers** groups configurations by address under **Official OpenAI**, **Official OpenRouter**, **Self-hosted** and **Other APIs**. Pin, reorder, sort by name or model, duplicate, edit or delete servers. A duplicate also copies its Keychain credential. The **Restart** action rechecks connectivity. **Settings → Home API Status** previews colored or monochrome dots, a status symbol, text only or a hidden indicator.

- **Model selection.** Follow the server default or select a model for a character. Search the catalog, refresh it or enter an exact model ID where supported. A failed refresh keeps the last usable list.
- **Capabilities.** OpenRouter supplies context sizes, supported reasoning levels and input types. For llama.cpp, EchoUI reads `/props?model=…`. It caches capabilities by server and model. The official OpenAI endpoint uses a built-in list of known multimodal models. A compatible proxy may expose fewer controls.
- **Thinking Effort.** **Default** leaves the parameter out of the request. Depending on the model, select **Instant**, **Minimal**, **Low**, **Medium**, **High**, **Extra High** or **Max**. The profile shows estimated usage against the context limit when available.
- **OpenRouter.** Settings reuses the last balance for five minutes. Open the balance row to refresh sooner or turn off **OpenRouter balance**. **Call settings** contains presets and overrides for the attribution headers.
- **Stream limits.** A server-sent event can contain up to 1,024 lines or 512 KiB, with up to 256 KiB per line. EchoUI limits the stream to 8 MiB and the generated output to 2 MiB.
- **Transport.** EchoUI stores API keys in the iOS Keychain and sends Bearer credentials over HTTPS only. Official endpoints use HTTPS. HTTP can expose prompts, replies and files. Only import a custom CA certificate you trust for that server. A changed endpoint or TLS policy may require entering the key again.

## Appearance and activity

Open **Settings → Chat Appearance** for global defaults or **Chat Appearance** in the profile for overrides. **This Chat** takes precedence over **This Bot**, then **Global**.

- Save a named theme, preview it in the carousel and edit it in **Chat Themes**. Editing a shared theme updates linked conversations. Existing custom character styles migrate to names such as **Mira’s Theme**. Deleting a theme keeps the current appearance in chats that used it.
- Set separate colors, transparency, corner radii and widths for your messages and replies. Choose **Full-Width Text** for an unboxed layout. Choose **Glass** or **Ultra Thin Material** separately for messages and notifications. In the theme editor, open **Wallpaper** to choose, crop, blur or darken a photo.
- **Falling Snow** applies across chats. Snow and animated generation dots fade around unboxed or transparent text. **Streaming → Fade In Streaming Text** controls how incoming text appears. **Chunk Time** changes the update interval for every chat from 10 to 1,000 ms, with a default of 33 ms. The model generates at its own speed.

Under **Settings → Data and storage**, **Storage usage** estimates saved conversation sizes by character, including variants and attachments. Inspect histories left by deleted characters, delete individual histories or remove all visible saved chats. Locked private chats are excluded. Deleting conversations here keeps characters, personas and server settings.

**Data usage** estimates traffic by day, week, month or year. **Token usage** separates your messages from character replies and counts variants. **Characters statistics** shows seven-day activity and character rankings. These estimates can differ from network counters and provider bills.

## Backups and recovery

Open **Settings → Local data backup**. Export and restore require device authentication. Both portable exports use `.frontendai-backup` and include **private chats**. Keep an export outside the app before upgrading or deleting it.

| Action | What it saves |
| --- | --- |
| **Export Active Store** | A database snapshot including committed journal changes, chats, files, summaries, pins, bookmarks, characters, scenarios, photos, personas, folders and server configurations. With encryption off the file is standalone SQLite. |
| **Export Full Backup** | The database plus text drafts, themes, wallpaper images and settings. API keys stay in Keychain. Reenter them on a new installation if needed. Caches and other recovery copies are excluded. |
| **Create Local Backup** | A database recovery copy inside the app. Deleting the app removes these copies. |

**Encrypt with Password** is on by default for both exports. EchoUI uses AES-256-GCM and derives the key with a fresh salt and PBKDF2-HMAC-SHA256 (600,000 iterations). Store the password separately. It cannot be recovered. Anyone with an unencrypted file can read its contents.

1. For a full or encrypted backup, allow about twice the size of the data in free space for the snapshot and archive, plus space at the destination. Keep the app open during preparation. You can cancel before saving.
2. **Import Backup File** validates the file and saves a **decrypted local recovery copy** even if you postpone restoration. Leave room for the imported copy and validation. Older SQLite exports remain readable. Only legacy JSON backups retain the 128 MiB archive and 96 MiB decoded limits.
3. Choose **Restore**, close the app and reopen it. The selected copy replaces the corresponding data at startup. A database-only restore moves current drafts into the previous recovery copy and leaves themes, wallpapers and settings in place. A full restore first preserves the previous database, drafts, wallpapers and settings together.
4. **Clean Up Older Backups** previews reclaimable space. It keeps the newest verified copy, newer copies and the copy scheduled for restoration. **Delete This Backup** also requires another verified copy to remain.

## Build from source

Use macOS, Xcode with the iOS 26 SDK and an iPhone simulator running iOS 26.0 or later. The Xcode project, scheme and build product retain the name `FrontendAI`. Simulator builds need no developer account.

```sh
git clone https://github.com/Adarsky/EchoUI.git
cd EchoUI
xcodebuild -project FrontendAI.xcodeproj -scheme FrontendAI \
  -configuration Release -destination 'generic/platform=iOS Simulator' build
```

For interactive development, open `FrontendAI.xcodeproj`, select **FrontendAI**, choose an iPhone simulator and press **⌘R**. To export an IPA, configure your team and bundle identifier, select the generic iOS build destination and use **Product → Archive → Distribute App** in Xcode. Choose an export method supported by your signing profile.

### Offline demo

For a Debug run in the simulator, open **Product → Scheme → Edit Scheme → Run → Arguments**. Add the flags on one row below as separate launch arguments. Remove them to return to the ordinary app.

| Arguments | What to try |
| --- | --- |
| `--stories-ui-testing` `--several-moments` `--mixed-photos` | Browse Mira’s bookmarks, swipe through photos, open the attached map and start a scenario. |
| `--stories-ui-testing` `--long-story` `--compact-ui` | Open Mira, send `/compact`, inspect a sample summary and pin a source. |
| `--streaming-chat-ui-testing` `--chat-table-math-preview` | Inspect an equation, table and selectable source. |

## Checks

**4.0.0 verification.** Release builds succeeded for iOS Simulator and generic iOS arm64. On iOS 26.2 simulators, 446 unit tests passed and the optional 5 GiB restore was skipped. Of 39 selected UI tests, 38 passed on the first run. A fast-stream check recorded an autoscroll jump at 3,000 simulated tokens per second. All three isolated reruns passed with unchanged thresholds.

From the repository root, set a destination that matches an installed simulator. Use a fresh simulator for UI tests since some tests change app preferences and use sample photos.

```sh
xcrun simctl list devices available
destination='platform=iOS Simulator,name=iPhone 17 Pro,OS=26.2'

# Swift Testing suites
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination "$destination" -parallel-testing-enabled NO \
  -only-testing:FrontendAITests

# Focused UI checks for stories, memory and backup export
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination "$destination" -parallel-testing-enabled NO \
  -only-testing:FrontendAIUITests/StoriesUITests \
  -only-testing:FrontendAIUITests/ChatCompactionUITests \
  -only-testing:FrontendAIUITests/BackupExportUITests

# All default unit and UI tests in the shared scheme
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination "$destination" -parallel-testing-enabled NO
```

See the [verification guide](Documentation/Testing.md) for the coverage map, release results, opt-in 5 GiB restore, scrolling stress tests, parser benchmark and manual checks.

## Project map

| Path | Contents |
| --- | --- |
| [App](FrontendAI/App) and [Core](FrontendAI/Core) | Startup, store recovery, data models, history, context and search |
| [Features](FrontendAI/Features) and [SharedUI](FrontendAI/SharedUI) | API clients, characters, chat, Markdown, personas, settings, usage and reusable controls |
| [Resources](FrontendAI/Resources) and [PreviewContent](FrontendAI/PreviewContent) | App icon, assets and Debug fixtures |
| [FrontendAITests](FrontendAITests) and [FrontendAIUITests](FrontendAIUITests) | Swift Testing and XCUITest suites |
| [Scripts](Scripts) and [Documentation](Documentation) | Benchmarks, guides, release notes and screenshots |

EchoUI is distributed under the [GNU General Public License v3](LICENSE).
