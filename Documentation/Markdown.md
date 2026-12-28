# Chat Markdown

**Settings > Customization > Markdown Instructions** is off by default. Enabling it adds formatting guidance, including spoiler tags, to the system prompt for the next reply in every chat. The app always renders Markdown and supported LaTeX in replies, regardless of this setting.

Select text in the chat composer or its expanded editor and choose **Format** to apply **Bold**, **Italic**, **Strikethrough**, **Code**, or **Spoiler**. The draft shows the Markdown markers. Select the same text and choose the checked style again to remove it. After sending, tap a hidden spoiler to reveal it.

Messages and the reasoning sheet share a native SwiftUI renderer backed by Foundation's full Markdown parser. Supported formatting includes headings (ATX and Setext), bold, italic, strikethrough, inline code, fenced and indented code blocks, nested ordered/unordered lists, task lists, block quotes, thematic breaks, links (including references and autolinks), images, and tables with column alignment and empty cells/rows. Code blocks scroll horizontally and have a copy button; wide tables scroll within the message bubble. Images retain their place in the text sequence and use their description while loading or on failure.

Markdown is parsed as each transport batch appears, including during generation. While a response is streaming, the mutable tail gets display-only closing markers for open italic, bold, bold-italic, strikethrough, and inline code. Link labels appear while their destination is arriving; links become interactive once complete. Escapes, intraword underscores, indented code, and fenced code keep their literal meaning. The raw message is never modified, and the exact Markdown is parsed again when generation ends, stops, or fails. The existing adaptive transport batching remains in place. Literal `\n` and `/n` sequences are preserved, including in code and URLs, and soft line breaks remain visible in chat.

Provisional completion uses at most eight iterative passes over a tail of at most 256 KiB. When either limit is reached, the renderer preserves the exact source. Repeated unfinished brackets therefore have bounded completion work, and unmatched angle brackets scan their remaining suffix once. These limits apply to provisional completion; Foundation still parses the resulting Markdown normally.

Italic and bold-italic text retain their dimmer 72% opacity. Fresh text fades in over roughly half a second while its formatting is already applied. Completed text stays still, including when a link becomes interactive. The streaming fade replaces the old block-only setting and defaults on. Turn it off under **Chat Appearance → Streaming → Fade In Streaming Text**. Reduce Motion disables the streaming fade and the movement from the composer to the message row.

For a short text draft at the bottom of the chat, a visual copy moves from the composer into the measured message row over 0.3 seconds. The animation tracks changes in the keyboard and composer insets. The keyboard can stay open as the bar returns to one line. Attachments, oversized or offscreen messages and sends while reading earlier messages skip the transition. Opening history or scrolling back to the row does not replay it.

The thinking panel fades and rises into place, and its completed status crossfades. Previous, next, and regenerate controls appear only after the reply stops streaming, including a manual interruption. Greeting messages never show these response controls. Their identity is saved with the message and copied when branching, so editing a greeting or changing the character does not turn it into a generated reply. Older histories recognize the greeting from the first assistant message and its original text. The response controls’ glass circles and glyphs share the same metrics, with at least 44-point touch targets. A successfully completed reply produces one light native haptic; history, failures, and manually stopped replies do not. Scrolling up reveals a button above the composer to return to the latest message and resume following. Native scroll positioning follows the bottom only while the reader is already following; sending a new message does not force a reader away from history. Regeneration and variant switching replace the cached row identity, bring the replacement into view, and position it using its measured top, so a shorter reply cannot retain the old reply’s estimated bottom. The latest regenerated reply resumes following as it grows; selecting an alternative keeps its beginning visible through lazy-layout corrections until the reader scrolls. Scroll targets belong to the message stack, with no separate bottom marker. Bottom following refreshes when content or usable viewport size changes; individual row positions are measured only while anchoring a replacement. Keyboard and composer inset changes re-anchor the bottom only when the reader is following.

Tap a link to see a native confirmation alert containing its destination, with Cancel and Continue actions. Hold a link to show its URL and Copy action; holding or copying never opens it or loads a web preview. This applies to links in messages and reasoning, including headings, lists, tables, and image fallback links.

Images initially show their description and a **Load image from [host]** button. Tapping that button starts the download for that image, and **Cancel image** stops it. **Open image link** uses the same external-link confirmation as ordinary links. In-app image downloads require HTTPS on the standard port, a DNS-style hostname, and no embedded credentials. Literal IP addresses, local hostname suffixes, and redirects are blocked. Hostname checks do not pin DNS resolution, so the displayed host and explicit decision to load remain part of the trust boundary.

The renderer recognizes `<spoiler>…</spoiler>`. It does not execute HTML or render web pages, Mermaid diagrams or syntax highlighting.

## LaTeX

Use `$x_i^2$` or `\(x_i^2\)` for inline math and `$$\frac{a}{b}$$` or `\[\frac{a}{b}\]` for display math. Display expressions can span multiple lines within a paragraph. Code spans, code blocks, escaped dollars and ordinary prices stay literal.

The parser protects formulas before Markdown processing and preserves UTF-8 byte offsets. During generation, a pending formula waits for its closing delimiter. A stopped or finished reply shows any unfinished expression as text. Core Text and UIKit measure and draw completed formulas locally on iOS 26 or later, without a web view, third-party library or network call. Inline formulas use TextKit attachments. An equation wider than its paragraph gets its own horizontally scrollable line.

- Supported notation includes fractions, binomials, indexed radicals, scripts, Greek letters, common operators and functions, scalable delimiters, accents and simple text groups. `ChatMathSymbols.swift` lists the available symbols and environments, including `matrix`, `pmatrix`, `cases`, `aligned` and `gathered`.
- The typesetter accepts up to 4,096 UTF-8 bytes and 1,024 math tokens per expression, with parser depth below 24 and at most 32 rows and 32 columns per matrix. Unsupported commands, invalid groups and oversized formulas fall back to readable source. The scanner can mark up to 6,400 expressions per parsed tail.
- Rasterization uses a scale of 1× to 3× and caps each image at 16,384 pixels wide, 4,096 pixels tall and 1.5 million pixels in total. The shared `NSCache` uses limits of 128 entries and 8 MiB. Its key includes the formula, display mode, size, color and scale.

## Following a reply

A streaming answer reserves the height of its response controls, leaving space above the composer. As more lines appear, additive Core Animation offsets ease the measured movement of the conversation. The buffer becomes the controls on completion. Manual scrolling pauses following, and Reduce Motion disables the easing.

## Rendering costs

- Each message holds only its current parsed document and, when viewed, its reasoning document. Unchanged text never reparses, including appearance changes and scrolling.
- Appends reuse completed blocks and reparse the last two containers plus new text. This preserves list/quote continuations, Setext headings, tables, and open fences. Edits and documents containing reference definitions use a full parse so earlier references stay correct.
- SwiftUI receives stable block identities and equatable subviews. Text uses native layout without a web view or per-token tasks. Streaming text uses a non-scrolling TextKit view so selection and link menus remain available. Its attributed text is rebuilt only when content or text appearance changes. Plain saved paragraphs use SwiftUI Text.
- Only the last three blocks of a streamed chat response are eligible for a new fade. Core Animation fades recent glyph rectangles without parsing, rebuilding attributed strings, or relaying out text on animation frames. At most 48 recent ranges are retained. Temporary masks are removed after the tail settles. No repeating timer runs while idle. The same text view stays in place when generation finishes, preserving layout and selection.
- Reveal history is shared above the choice of renderer so completing a link does not fade old text again. Paragraphs containing links use the same native view for exact hit testing and context menus.
- Images are downsampled off the main actor to at most 1,200 pixels on their longest side; the decoded image cache is limited to 24 MiB / 24 entries. At most two image downloads run concurrently. Each response is limited to 16 MiB: oversized declared lengths are rejected at the headers, and chunked bodies are checked before each buffer append. Downloads use isolated ephemeral sessions without shared cookies, credentials, or disk cache; every session is invalidated on completion or cancellation. Image loading does not delay text formatting.

A document with a single very long open paragraph, list, code fence, or reference definitions still needs to parse that container/document on each displayed batch. The optimization reduces repeated work; it does not make arbitrary documents constant cost. Reasoning is parsed only when its sheet reads it.

## Validation

`ChatSystemPromptTests` checks the optional instructions. `ChatMarkdownMathTests` covers delimiter splits, literal contexts, spoilers and incremental parsing. `ChatMathLayoutStressTests` compares text, baselines and glyph positions on completed TextKit lines through streaming and finalization at nine widths and two Dynamic Type sizes. `ChatMathWidthIntegrationTests` checks the position of a fraction, a word and an emoji in 45%, 76% and 78% message bubbles at Accessibility 3. `ChatFollowStressUITests` measures scrolling during generation, manual reading and wide-formula panning.

The scroll fixture delivers deterministic text fragments as simulated tokens using an elapsed clock and at most 30 transport batches per second. It runs separate four-second profiles at 5, 60 and 3,000 tokens per second, plus one second each at 3, 3,000, 12 and 60 tokens per second. Each run samples visible TextKit line positions in the presentation layer, then exercises manual scrolling during additional output. These rates describe the input workload, independent of the inference speed or tokenizer of any particular model.

A separate 200-token-per-second run starts with 400 ms batches so XCTest can schedule gestures between animations. If the drag misses active motion, the test also tries 125 ms batches and then the original 30 Hz delivery clock. Every attempt must preserve the touched position. The test taps the moving conversation, verifies that following continues, then drags while the text is still moving. It measures the same line from both the last display sample and the instant of touch-down, then checks for drift while more output arrives.

Run these checks from the repository root with an installed iOS 26 simulator.

```sh
xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
  -parallel-testing-enabled NO \
  -only-testing:FrontendAITests/ChatSystemPromptTests \
  -only-testing:FrontendAITests/ChatMarkdownMathTests \
  -only-testing:FrontendAITests/ChatMathRendererTests \
  -only-testing:FrontendAITests/ChatMathLayoutStressTests \
  -only-testing:FrontendAITests/ChatMathWidthIntegrationTests \
  -only-testing:FrontendAIUITests/ChatFollowStressUITests
```

Set `TEST_RUNNER_CHAT_TEST_ALL_WIDTHS=1` before the command to run the TextKit checks at every slider step from 45% to 100%, plus full-width text and the two fixed widths of 180 and 328 pt. To repeat the UI checks across message widths, run the following loop. These settings apply only to the fixture and leave saved preferences unchanged.

```sh
for width in 45 60 82 100 full; do
  TEST_RUNNER_CHAT_TEST_WIDTH="$width" xcodebuild test -project FrontendAI.xcodeproj -scheme FrontendAI \
    -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' \
    -parallel-testing-enabled NO -only-testing:FrontendAIUITests/ChatFollowStressUITests
done
```

`ChatMarkdownTests` covers block and inline formatting, task markers, escaped code and URLs, safe links, empty table rows, images, cache invalidation, model variants/edits, and equivalence between incremental and fresh parsing. `ChatMarkdownStreamingTests` checks provisional formatting, literal contexts, exact parsing after completion, and large unfinished delimiter sequences. `ChatMarkdownImageSecurityTests` checks rendering without an automatic request, address and redirect restrictions, early size rejection for declared and chunked bodies, and cancellation of active and queued downloads. `ChatTextRevealTests` covers bounded reveal history, unchanged text, Unicode, disabling animation, and one-time sending. `ChatInteractionTests` covers completion feedback eligibility, controls during thinking/regeneration/interruption, and scroll-following state. `ChatInteractionUITests` verifies those controls on screen, equal touch targets, editing disabled during generation, and returning to the latest message. `ChatScrollRegressionUITests` covers multiline composer collapse with the keyboard open, preserving a reading position on send, regeneration of a long reply, and switching between long and short responses. `MarkdownUITests` exercises unfinished italic and a complete local stream through the real chat screen. `MarkdownLinkUITests` checks link-specific copy menus, cancellation, and confirmed opening without launching an external app; `ChatMarkdownLinkStyleTests` checks native text styling and Dynamic Type.

For visual verification without a server, launch a Debug build with `--streaming-chat-ui-testing --autoplay-streaming`. The fixture uses the production composer, rows, scrolling, Markdown, and animations. Add `--chat-long-history` to inspect sending and scrolling in a longer conversation. For deterministic phase-by-phase interaction tests, use `--chat-controls-ui-testing` instead of autoplay, then send and use Think, Reply, and Finish.

## Parser benchmark

Run this standalone benchmark from the repository root on macOS.

```sh
swiftc -O -module-cache-path /tmp/markdown-module-cache \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownBlock.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownInline.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownMath.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownParser.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownSpoilers.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownStreamingSource.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownRenderer.swift \
  Scripts/MarkdownBenchmark.swift -o /tmp/markdown-benchmark
/tmp/markdown-benchmark
```

The benchmark appends 100 formatted paragraphs to a 200-paragraph history. One optimized macOS run parsed 9,740 bytes in 0.048 seconds incrementally and 1,229,937 bytes in 3.631 seconds with a full parse per update. That reduced parsed bytes by 99.2%. Another 1,000 unchanged reads took 0.031 seconds and triggered zero parses. This workload measures Markdown parsing only. It excludes math rasterization, iOS layout, scrolling and power use.
