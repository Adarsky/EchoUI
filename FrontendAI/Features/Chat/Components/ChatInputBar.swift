import SwiftUI
import UIKit

struct ChatInputBar: View {
    @Binding var inputText: String
    let isGenerating: Bool
    let isThinking: Bool
    let placeholder: String
    let attachments: ChatAttachmentDraft?

    let onSend: (ChatSendSource?) -> Void
    let onStop: () -> Void
    let onGenerateResponse: (() -> Void)?
    let onMeasuredHeightChange: (CGFloat) -> Void
    var hidesDepartingText = false

    @FocusState private var isInputFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var inputFieldWidth: CGFloat = 0
    @State private var isExpandedEditorPresented = false
    @State private var showsExpandButton = false
    @State private var sendGeometry: ChatSendGeometry?

    private var inputLineLimit: Int {
        hasInlineTray ? (dynamicTypeSize.isAccessibilitySize ? 1 : 2) : 5
    }
    private let minimumInputHeight: CGFloat = 44
    private let inputVerticalPadding: CGFloat = 10
    private var hasAttachmentButton: Bool { attachments?.support.isAvailable == true }
    private var inputLeadingPadding: CGFloat {
        if hasInlineTray { return 10 }
        return hasAttachmentButton ? minimumInputHeight + 4 : 14
    }
    private var trayHeight: CGFloat {
        ChatAttachmentTray.height(for: attachments, compact: verticalSizeClass == .compact)
    }
    private var hasTray: Bool { trayHeight > 0 }
    private var hasInlineTray: Bool { hasTray && verticalSizeClass == .compact }
    private let focusedHorizontalPadding: CGFloat = 16
    private let idleHorizontalPadding: CGFloat = 42
    private let idleInputMaxWidth: CGFloat = 560
    private let sendButtonSize = CGSize(width: 40, height: 32)
    private let focusAnimation: Animation = .easeInOut(duration: 0.18)

    init(
        inputText: Binding<String>,
        isGenerating: Bool,
        isThinking: Bool,
        placeholder: String,
        attachments: ChatAttachmentDraft? = nil,
        onSend: @escaping (ChatSendSource?) -> Void,
        onStop: @escaping () -> Void,
        onGenerateResponse: (() -> Void)? = nil,
        onMeasuredHeightChange: @escaping (CGFloat) -> Void = { _ in },
        hidesDepartingText: Bool = false
    ) {
        self._inputText = inputText
        self.isGenerating = isGenerating
        self.isThinking = isThinking
        self.placeholder = placeholder
        self.attachments = attachments
        self.onSend = onSend
        self.onStop = onStop
        self.onGenerateResponse = onGenerateResponse
        self.onMeasuredHeightChange = onMeasuredHeightChange
        self.hidesDepartingText = hidesDepartingText
    }

    private enum ButtonVisualState: Equatable {
        case idle
        case reply
        case thinking
        case generating

        var symbolName: String {
            switch self {
            case .idle:
                return "arrow.up"
            case .reply:
                return "sparkles"
            case .thinking:
                return "ellipsis"
            case .generating:
                return "stop.fill"
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .idle: "Send message"
            case .reply: "Generate response"
            case .thinking, .generating: "Stop generating"
            }
        }
    }

    private var buttonVisualState: ButtonVisualState {
        if isGenerating { return isThinking ? .thinking : .generating }
        if !hasTray && onGenerateResponse != nil && inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .reply
        }
        return .idle
    }

    private var inputFieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: minimumInputHeight / 2, style: .continuous)
    }

    private var inputFont: Font {
        .body
    }

    private var inputSizingText: String {
        guard !inputText.isEmpty else { return " " }
        return inputText.hasSuffix("\n") ? inputText + " " : inputText
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                inputField
                    .frame(maxWidth: inputBarMaxWidth)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, inputBarHorizontalPadding)
            .animation(focusAnimation, value: isInputFocused)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.composer")
        .fullScreenCover(
            isPresented: $isExpandedEditorPresented,
            onDismiss: restoreInputFocus
        ) {
            ExpandedTextEditorSheet(
                text: $inputText,
                title: "Edit Message",
                placeholder: placeholder,
                allowsChatFormatting: true
            )
        }
        .onDisappear {
            // Sending keeps focus; leaving the screen releases it.
            isInputFocused = false
        }
    }

    private var inputBarMaxWidth: CGFloat {
        isInputFocused || hasInlineTray ? .infinity : idleInputMaxWidth
    }

    private var inputBarHorizontalPadding: CGFloat {
        if hasTray || (isInputFocused && hasAttachmentButton) { return 12 }
        return isInputFocused ? focusedHorizontalPadding : idleHorizontalPadding
    }

    private var sendButtonInset: CGFloat {
        (minimumInputHeight - sendButtonSize.height) / 2
    }

    private var inputTrailingPadding: CGFloat {
        sendButtonSize.width + 2 * sendButtonInset
    }

    private var inputField: some View {
        // Keep the text field alive across rotations. Above a landscape keyboard
        // the attachment strip shares a row with the editor.
        let layout = hasInlineTray ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            if let attachments, hasTray {
                ChatAttachmentTray(draft: attachments, height: trayHeight, inputFocused: $isInputFocused)
                    .padding(.leading, hasInlineTray && hasAttachmentButton ? 40 : 0)
            }
            editor
        }
        .glassEffect(.regular.interactive(), in: inputFieldShape)
        .overlay(alignment: hasInlineTray ? .leading : .bottomLeading) {
            if let attachments, hasAttachmentButton {
                ChatAttachmentButton(draft: attachments)
                    .padding(.leading, 2)
                    .disabled(isGenerating)
            }
        }
        .overlay(alignment: hasInlineTray && !showsExpandButton ? .trailing : .bottomTrailing) {
            sendButton.disabled(attachments?.loading == true)
        }
        .overlay(alignment: .topTrailing) {
            expandButton
                .padding(.top, hasInlineTray ? 0 : trayHeight)
                .opacity(showsExpandButton ? 1 : 0)
                .allowsHitTesting(showsExpandButton)
                .accessibilityHidden(!showsExpandButton)
        }
        .onChange(of: trayHeight) { publishMeasuredHeight() }
        .onChange(of: hasAttachmentButton) { publishMeasuredHeight() }
    }

    private var editor: some View {
        // Only current draft text determines the height. A multiline TextField can
        // keep its previous intrinsic height briefly after clearing or dismissing the keyboard.
        ZStack(alignment: .topLeading) {
            Text(verbatim: inputSizingText)
                .font(inputFont)
                .lineLimit(inputLineLimit)
                .padding(.vertical, inputVerticalPadding)
                .padding(.leading, inputLeadingPadding)
                .padding(.trailing, inputTrailingPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hidden()
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: minimumInputHeight, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            TextField(placeholder, text: $inputText, axis: .vertical)
                .accessibilityIdentifier("chat.input")
                .font(inputFont)
                .textFieldStyle(.plain)
                .lineLimit(1...inputLineLimit)
                .padding(.vertical, inputVerticalPadding)
                .padding(.leading, inputLeadingPadding)
                .padding(.trailing, inputTrailingPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .focused($isInputFocused)
                .opacity(hidesDepartingText && inputText.isEmpty ? 0 : 1)
        }
        .background {
            ChatSendGeometryReader { sendGeometry = $0 }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .preference(key: ChatInputBarWidthPreferenceKey.self, value: proxy.size.width)
            }
        }
        .contentShape(inputFieldShape)
        .onTapGesture {
            isInputFocused = true
        }
        .onAppear {
            publishMeasuredHeight()
        }
        .onChange(of: inputText) { _, _ in
            publishMeasuredHeight()
        }
        .onChange(of: dynamicTypeSize) { _, _ in
            publishMeasuredHeight()
        }
        .onPreferenceChange(ChatInputBarWidthPreferenceKey.self) { width in
            guard width > 0 else { return }
            inputFieldWidth = width
            publishMeasuredHeight(for: width)
        }
        .animation(focusAnimation, value: showsExpandButton)
    }

    private var sendButton: some View {
        let visualState = buttonVisualState

        return Button(action: performPrimaryAction) {
            Image(systemName: visualState.symbolName)
                .font(.system(size: 18, weight: .semibold))
                .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
                .foregroundStyle(.black)
                .frame(width: sendButtonSize.width, height: sendButtonSize.height)
                .symbolEffect(
                    .breathe.pulse.byLayer,
                    options: .repeat(.continuous),
                    isActive: visualState == .thinking
                )
                .glassEffect(.regular.tint(.white).interactive())
                .padding(sendButtonInset)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(visualState.title)
        .animation(.easeInOut(duration: 0.28), value: visualState)
    }

    private var expandButton: some View {
        Button(
            "Expand editor",
            systemImage: "arrow.up.left.and.arrow.down.right",
            action: presentExpandedEditor
        )
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(width: inputTrailingPadding, height: minimumInputHeight)
        .contentShape(.rect)
        .buttonStyle(.plain)
    }

    private func performPrimaryAction() {
        switch buttonVisualState {
        case .thinking, .generating:
            onStop()
            return
        case .reply:
            onGenerateResponse?()
            return
        case .idle:
            break
        }

        if hasTray {
            if attachments?.loading != true { onSend(nil) }
            return
        }
        guard !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if ChatCompactionPlan.command(inputText) != nil {
            // This opens a sheet and never inserts a bubble.
            isInputFocused = false
            onSend(nil)
            return
        }
        // A scrolled editor can show a different text slice from the static source layout.
        let geometry = measuredInputMetrics(for: inputFieldWidth).lineCount <= inputLineLimit ? sendGeometry : nil
        let source = geometry.map {
            ChatSendSource(text: inputText, geometry: $0,
                           textLeadingInset: inputLeadingPadding, textTrailingInset: inputTrailingPadding,
                           textVerticalInset: inputVerticalPadding)
        }
        // Keep the editor and keyboard in place while the text becomes a message.
        onSend(source)
    }

    private func presentExpandedEditor() {
        isInputFocused = false
        isExpandedEditorPresented = true
    }

    private func restoreInputFocus() {
        isInputFocused = true
    }

    private func publishMeasuredHeight(for width: CGFloat? = nil) {
        let metrics = measuredInputMetrics(for: width ?? inputFieldWidth)
        Task { @MainActor in
            showsExpandButton = !inputText.isEmpty && metrics.lineCount >= inputLineLimit
            onMeasuredHeightChange(hasInlineTray ? max(metrics.height, trayHeight) : metrics.height + trayHeight)
        }
    }

    private func measuredInputMetrics(for inputWidth: CGFloat) -> (height: CGFloat, lineCount: Int) {
        guard inputWidth > 0 else { return (minimumInputHeight, 1) }

        let textWidth = max(1, inputWidth - inputLeadingPadding - inputTrailingPadding)
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith:
            UITraitCollection(preferredContentSizeCategory: dynamicTypeSize.uiContentSizeCategory))
        let textHeight = (inputSizingText as NSString).boundingRect(
            with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        ).height
        let lineCount = max(1, Int(ceil((textHeight / font.lineHeight) - 0.01)))
        let maxTextHeight = font.lineHeight * CGFloat(inputLineLimit)
        let height = max(
            minimumInputHeight,
            ceil(min(textHeight, maxTextHeight) + inputVerticalPadding * 2)
        )

        return (height, lineCount)
    }

}

private struct ChatInputBarWidthPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ChatInputBarPreviewHost: View {
    @State private var inputText: String
    @State private var isGenerating: Bool
    @State private var isThinking: Bool

    init(inputText: String = "", isGenerating: Bool = false, isThinking: Bool = false) {
        _inputText = State(initialValue: inputText)
        _isGenerating = State(initialValue: isGenerating)
        _isThinking = State(initialValue: isThinking)
    }

    var body: some View {
        ChatInputBar(
            inputText: $inputText,
            isGenerating: isGenerating,
            isThinking: isThinking,
            placeholder: "Message Assistant",
            onSend: { _ in },
            onStop: {
                isGenerating = false
                isThinking = false
            }
        )
        .padding(.vertical, 8)
    }
}

#Preview("Idle") {
    ChatInputBarPreviewHost()
}

#Preview("Generating") {
    ChatInputBarPreviewHost(inputText: "Draft prompt...", isGenerating: true)
}

#Preview("Thinking") {
    ChatInputBarPreviewHost(inputText: "Draft prompt...", isGenerating: true, isThinking: true)
}
