# Chat Markdown

Messages and the reasoning sheet share a native SwiftUI renderer backed by Foundation's full Markdown parser. Supported formatting includes headings (ATX and Setext), bold, italic, strikethrough, inline code, fenced and indented code blocks, nested ordered/unordered lists, task lists, block quotes, thematic breaks, links (including references and autolinks), images, and tables with column alignment and empty cells/rows. Code blocks scroll horizontally and have a copy button; wide tables scroll within the message bubble. Images retain their place in the text sequence and use their description while loading or on failure.

Markdown is parsed as each transport batch appears, including during generation. While a response is streaming, the mutable tail gets display-only closing markers for open italic, bold, bold-italic, strikethrough, and inline code. Link labels appear while their destination is arriving; links become interactive once complete. Escapes, intraword underscores, indented code, and fenced code keep their literal meaning. The raw message is never modified, and the exact Markdown is parsed again when generation ends, stops, or fails. The existing adaptive transport batching remains in place. Literal `\n` and `/n` sequences are preserved, including in code and URLs, and soft line breaks remain visible in chat.

Italic and bold-italic text retain their dimmer 72% opacity. Fresh text fades in over roughly half a second while its formatting is already applied. Completed text stays still, including when a link becomes interactive. The new streaming fade defaults on and replaces the old block-only setting; it can be disabled in Message Text settings. Reduce Motion disables streaming fades and replaces the send movement with a short opacity animation.

Sending a message uses a short 18-point lift and fade over 0.32 seconds, while preserving the existing scroll-following choice. The motion uses a fixed offset, so changing scroll or keyboard geometry cannot redirect the bubble mid-animation. The keyboard dismisses after a successful send. The composer is sized by the current draft, with the native text field laid over that size; clearing a multiline draft immediately returns the bar to one line. This animation is consumed once by the new user message, so scrolling or loading history does not replay it.

The thinking panel fades and rises into place, and its completed status crossfades. Previous, next, and regenerate controls appear only after the reply stops streaming, including a manual interruption. Greeting messages never show these response controls. Their identity is saved with the message and copied when branching, so editing a greeting or changing the character does not turn it into a generated reply. Older histories recognize the greeting from the first assistant message and its original text. The response controls’ glass circles and glyphs share the same metrics, with at least 44-point touch targets. A successfully completed reply produces one light native haptic; history, failures, and manually stopped replies do not. Scrolling up reveals a button above the composer to return to the latest message and resume following. Native scroll positioning follows the bottom only while the reader is already following; sending a new message does not force a reader away from history. Regeneration and variant switching replace the cached row identity, bring the replacement into view, and position it using its measured top, so a shorter reply cannot retain the old reply’s estimated bottom. The latest regenerated reply resumes following as it grows; selecting an alternative keeps its beginning visible through lazy-layout corrections until the reader scrolls. Scroll targets belong to the message stack, with no separate bottom marker. Bottom following refreshes when content or usable viewport size changes; individual row positions are measured only while anchoring a replacement. Keyboard and composer inset changes re-anchor the bottom only when the reader is following.

Tap a link to see a native confirmation alert containing its destination, with Cancel and Continue actions. Hold a link to show its URL and Copy action; holding or copying never opens it or loads a web preview. This applies to links in messages and reasoning, including headings, lists, tables, and image fallback links.

Raw HTML is not executed or laid out as a web page. Math/LaTeX, Mermaid, and syntax highlighting are separate extensions and are not part of this renderer.

## Rendering costs

- Each message holds only its current parsed document and, when viewed, its reasoning document. Unchanged text never reparses, including appearance changes and scrolling.
- Appends reuse completed blocks and reparse the last two containers plus new text. This preserves list/quote continuations, Setext headings, tables, and open fences. Edits and documents containing reference definitions use a full parse so earlier references stay correct.
- SwiftUI receives stable block identities and equatable subviews. Text uses native layout without a web view or per-token tasks. Streaming text uses a non-scrolling TextKit view so selection and link menus remain available. Its attributed text is rebuilt only when content or text appearance changes. Saved text without links retains SwiftUI Text.
- Core Animation fades only recent glyph rectangles without parsing, rebuilding attributed strings, or relaying out text on animation frames. At most 48 recent ranges are retained. Temporary masks are removed after the tail settles; no repeating timer runs while idle. The same text view stays in place when generation finishes, preserving layout and selection.
- Reveal history is shared above the choice of renderer so completing a link does not fade old text again. Paragraphs containing links use the same native view for exact hit testing and context menus.
- Images are downsampled off the main actor to at most 1,200 pixels on their longest side; the decoded image cache is limited to 24 MB / 24 entries. Image loading does not delay text formatting.

A document with a single very long open paragraph, list, code fence, or reference definitions still needs to parse that container/document on each displayed batch. The optimization reduces repeated work; it does not make arbitrary documents constant cost. Reasoning is parsed only when its sheet reads it.

## Validation

`ChatMarkdownTests` covers block and inline formatting, task markers, escaped code and URLs, safe links, empty table rows, images, cache invalidation, model variants/edits, and equivalence between incremental and fresh parsing. `ChatMarkdownStreamingTests` checks provisional formatting, literal contexts, and exact parsing after completion. `ChatTextRevealTests` covers bounded reveal history, unchanged text, Unicode, disabling animation, and one-time sending. `ChatInteractionTests` covers completion feedback eligibility, controls during thinking/regeneration/interruption, and scroll-following state. `ChatInteractionUITests` verifies those controls on screen, equal touch targets, and returning to the latest message. `ChatScrollRegressionUITests` covers multiline composer collapse with the keyboard open, preserving a reading position on send, regeneration of a long reply, and switching between long and short responses. `MarkdownUITests` exercises unfinished italic and a complete local stream through the real chat screen. `MarkdownLinkUITests` checks link-specific copy menus, cancellation, and confirmed opening without launching an external app; `ChatMarkdownLinkStyleTests` checks native text styling and Dynamic Type.

For visual verification without a server, launch a Debug build with `--streaming-chat-ui-testing --autoplay-streaming`. The fixture uses the production composer, rows, scrolling, Markdown, and animations. Add `--chat-long-history` to inspect sending and scrolling in a longer conversation. For deterministic phase-by-phase interaction tests, use `--chat-controls-ui-testing` instead of autoplay, then send and use Think, Reply, and Finish.

Run the reproducible parser benchmark from the repository root on macOS:

```sh
swiftc -O -module-cache-path /tmp/markdown-module-cache \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownBlock.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownInline.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownParser.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownStreamingSource.swift \
  FrontendAI/Features/Chat/Markdown/ChatMarkdownRenderer.swift \
  Scripts/MarkdownBenchmark.swift -o /tmp/markdown-benchmark
/tmp/markdown-benchmark
```

The workload appends 100 formatted paragraphs after a 200-paragraph history and compares incremental streaming parsing with fully parsing the same source on every update. A local optimized run parsed 9,740 bytes versus 1,229,937 bytes (99.2% less), taking approximately 0.05 seconds versus 3.3 seconds. These are host parser measurements, not device CPU/GPU or battery measurements; timings vary by hardware and build configuration.
