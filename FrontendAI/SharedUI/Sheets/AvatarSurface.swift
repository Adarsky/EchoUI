import SwiftUI
import UIKit

/// A fixed overlay. SwiftUI owns selection and gestures, while this view moves
/// the existing image, labels and button together without rebuilding the list.
struct AvatarSurface: View, Animatable {
    let motion: CharacterAvatarScroll
    let name: String
    let symbol: String
    let photos: [Data]
    @Binding var page: Int
    let direction: CGFloat
    var pagePosition: CGFloat
    let showPhoto: () -> Void
    let addPhoto: (() -> Void)?

    var animatableData: CGFloat {
        get { pagePosition }
        set { pagePosition = newValue }
    }

    // Interpolate the page in SwiftUI before forwarding it to UIKit. The
    // representable itself only receives the final value on gesture release.
    var body: some View {
        Bridge(surface: self)
    }

    private struct Bridge: UIViewRepresentable {
        let surface: AvatarSurface

        func makeUIView(context: Context) -> AvatarSurfaceView {
            AvatarSurfaceView()
        }

        func updateUIView(_ view: AvatarSurfaceView, context: Context) {
            surface.motion.surface = view
            view.configure(surface)
        }
    }
}

final class AvatarSurfaceView: UIView {
    private let portrait = AvatarPortrait()
    private let shade = CAGradientLayer()
    private let camera = UIButton(type: .system)
    private let caption = AvatarLabels()
    private let whiteCaption = AvatarLabels()
    private var configuration: AvatarSurface?
    private var measuredWidth: CGFloat = 0
    private var transition = AvatarTransition()
    private var link: CADisplayLink?
    private var lastTarget: CFTimeInterval?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(caption)
        addSubview(portrait)
        portrait.accessibilityElementsHidden = true
        portrait.clipsToBounds = true
        portrait.layer.cornerCurve = .circular
        portrait.layer.addSublayer(shade)
        shade.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.45).cgColor,
                        UIColor(white: 0.115, alpha: 0.76).cgColor]
        portrait.addSubview(whiteCaption)
        whiteCaption.overrideUserInterfaceStyle = .dark
        whiteCaption.subtitle.textColor = UIColor(white: 1, alpha: 0.8)
        whiteCaption.accessibilityElementsHidden = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: AvatarSurfaceView, _) in
            view.measuredWidth = 0
            view.setNeedsLayout()
        }

        addSubview(camera)
        var button = UIButton.Configuration.glass()
        button.cornerStyle = .capsule
        button.baseForegroundColor = .white
        button.baseBackgroundColor = .black.withAlphaComponent(0.32)
        button.contentInsets = .zero
        button.image = UIImage(systemName: "camera.fill")
        button.preferredSymbolConfigurationForImage = .init(pointSize: 17, weight: .medium)
        camera.configuration = button
        camera.bounds.size = CGSize(width: 38, height: 38)
        camera.accessibilityLabel = String(localized: "Add profile photo")
        camera.accessibilityIdentifier = "character.avatar.add"
        camera.addAction(UIAction { [weak self] _ in self?.configuration?.addPhoto?() }, for: .touchUpInside)
        portrait.accessibilityCustomActions = [UIAccessibilityCustomAction(name: String(localized: "Collapse")) { [weak self] _ in
            self?.configuration?.motion.move(to: false)
            return true
        }]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // Only the camera owns touches. Vertical pulls and carousel swipes start
    // on the underlying list, even when the photo fills the whole header.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, !camera.isHidden, camera.alpha > 0.1,
              camera.frame.insetBy(dx: -3, dy: -3).contains(point) else { return nil }
        return camera
    }

    func configure(_ next: AvatarSurface) {
        if configuration?.name != next.name {
            caption.name.text = next.name
            whiteCaption.name.text = next.name
            measuredWidth = 0
        }
        portrait.configure(next)
        configuration = next
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { setNeedsLayout() }
    }

    // The pan recognizer, scroll view and display link can all fire in a
    // single refresh. Commit their latest geometry together before display.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let config = configuration, let window, bounds.width > 0 else { return }
        let motion = config.motion
        guard let row = motion.rowFrame(in: self), row.height > 0, row.maxY > 0 else {
            isHidden = true
            stop()
            return
        }
        let expanded = motion.revealed && !config.photos.isEmpty
        transition.setExpanded(expanded, fast: motion.isFlick, animated: !motion.reduceMotion && !isHidden)
        isHidden = false
        if portrait.isAccessibilityElement != expanded {
            portrait.isAccessibilityElement = expanded
            portrait.accessibilityElementsHidden = !expanded
            portrait.accessibilityIdentifier = expanded ? "character.avatar.carousel" : nil
        }
        if transition.isMoving, link == nil {
            let display = CADisplayLink(target: self, selector: #selector(frame(_:)))
            if let screen = window.windowScene?.screen, screen.maximumFramesPerSecond > 60 {
                let maximum = Float(screen.maximumFramesPerSecond)
                display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
            }
            display.add(to: .main, forMode: .common)
            link = display
        } else if !transition.isMoving {
            stop()
        }
        if measuredWidth != bounds.width {
            caption.measure(width: bounds.width)
            measuredWidth = bounds.width
        }

        let inset = max(0, convert(CGPoint.zero, to: window).y)
        let layout = AvatarLayout(row: row, width: bounds.width, inset: inset, offset: motion.offset,
                                  pose: transition.pose, reduceMotion: motion.reduceMotion, direction: config.direction)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        portrait.frame = layout.image
        portrait.layer.cornerRadius = layout.cornerRadius
        portrait.alpha = layout.opacity
        portrait.placeImages(position: config.pagePosition, direction: config.direction, transition: transition)
        let height = min(max(154, caption.bounds.height + 94), portrait.bounds.height)
        shade.frame = CGRect(x: 0, y: portrait.bounds.height - height, width: portrait.bounds.width, height: height)
        shade.opacity = Float(min(1, transition.pose.progress * 2))
        let bottom = row.maxY - 20
        let progress = transition.pose.progress
        caption.place(width: bounds.width, bottom: bottom, progress: progress, direction: config.direction)
        caption.alpha = layout.captionOpacity
        whiteCaption.frame = caption.frame.offsetBy(dx: -layout.image.minX, dy: -layout.image.minY)
        whiteCaption.name.frame = caption.name.frame
        whiteCaption.subtitle.frame = caption.subtitle.frame
        whiteCaption.alpha = caption.alpha
        camera.center = layout.camera
        camera.alpha = layout.cameraOpacity
        camera.isHidden = config.addPhoto == nil
    }

    @objc private func frame(_ display: CADisplayLink) {
        transition.advance(by: display.targetTimestamp - (lastTarget ?? display.timestamp))
        lastTarget = display.targetTimestamp
        setNeedsLayout()
    }

    private func stop() {
        link?.invalidate()
        link = nil
        lastTarget = nil
    }
}

private final class AvatarLabels: UIView {
    let name = UILabel()
    let subtitle = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let title = UIFont.preferredFont(forTextStyle: .title1)
        name.font = UIFont(descriptor: title.fontDescriptor.withSymbolicTraits(.traitBold) ?? title.fontDescriptor, size: 0)
        name.numberOfLines = 2
        name.minimumScaleFactor = 0.78
        name.adjustsFontSizeToFitWidth = true
        name.adjustsFontForContentSizeCategory = true
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.text = String(localized: "Character profile")
        subtitle.textColor = .secondaryLabel
        addSubview(name)
        addSubview(subtitle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func measure(width: CGFloat) {
        let limit = CGSize(width: max(1, width - 100), height: .greatestFiniteMagnitude)
        name.bounds.size = name.sizeThatFits(limit)
        subtitle.bounds.size = subtitle.sizeThatFits(limit)
        bounds.size = CGSize(width: width, height: name.bounds.height + 4 + subtitle.bounds.height)
    }

    func place(width: CGFloat, bottom: CGFloat, progress: CGFloat, direction: CGFloat) {
        frame.origin = CGPoint(x: 0, y: bottom - bounds.height)
        for label in [name, subtitle] {
            let travel = (width - label.bounds.width) / 2 - 22
            label.frame.origin = CGPoint(x: (width - label.bounds.width) / 2 - direction * travel * progress,
                                         y: label === name ? 0 : name.bounds.height + 4)
        }
    }
}

private final class AvatarPortrait: UIView {
    private var images: [Int: UIImageView] = [:]
    private var page = 0
    private var outgoing: UIImageView?
    private var photos: [Data] = []
    private var symbol: String?
    private var activate: (() -> Void)?
    private var select: ((Int) -> Void)?

    func configure(_ config: AvatarSurface) {
        activate = config.showPhoto
        select = { direction in
            let next = config.page + direction
            if config.photos.indices.contains(next) { config.page = next }
        }
        accessibilityLabel = String(localized: "View profile photo")
        accessibilityTraits = [.button, .adjustable]
        accessibilityValue = "\(config.page + 1) of \(config.photos.count)"
        if photos != config.photos || symbol != config.symbol {
            outgoing?.removeFromSuperview()
            outgoing = nil
            images.values.forEach { $0.removeFromSuperview() }
            images.removeAll()
            photos = config.photos
            symbol = config.symbol
            backgroundColor = photos.isEmpty ? tintColor.withAlphaComponent(0.13) : nil
        } else if !config.motion.revealed, page != 0, config.page == 0 {
            // Selection resets on collapse. Keep the viewed photo above the
            // current one until the portrait has shrunk back into a circle.
            outgoing?.removeFromSuperview()
            outgoing = images.removeValue(forKey: page)
        }
        page = config.page
        for index in images.keys where index != 0 && abs(index - page) > 1 {
            images.removeValue(forKey: index)?.removeFromSuperview()
        }
        let neighbors = (page - 1)..<(page + 2)
        let indices = photos.isEmpty ? 0..<1 : neighbors.clamped(to: photos.indices)
        for index in indices where images[index] == nil {
            let picture = UIImageView()
            picture.clipsToBounds = true
            if !photos.isEmpty, let image = UIImage(data: photos[index]) {
                picture.image = image
                picture.contentMode = .scaleAspectFill
            } else {
                picture.image = UIImage(systemName: photos.isEmpty ? config.symbol : "photo")
                picture.contentMode = .scaleAspectFit
            }
            images[index] = picture
            insertSubview(picture, at: 0)
        }
        if let outgoing, let current = images[0] {
            insertSubview(outgoing, aboveSubview: current)
        }
    }

    func placeImages(position: CGFloat, direction: CGFloat, transition: AvatarTransition) {
        for (index, image) in images {
            if photos.isEmpty {
                image.frame = bounds.insetBy(dx: 22, dy: 22)
            } else {
                image.frame = bounds.offsetBy(dx: (CGFloat(index) - position) * direction * bounds.width, dy: 0)
            }
        }
        if let outgoing {
            outgoing.frame = bounds
            outgoing.alpha = transition.outgoingOpacity
            if outgoing.alpha == 0 {
                outgoing.removeFromSuperview()
                self.outgoing = nil
            }
        }
    }

    override func accessibilityActivate() -> Bool {
        activate?()
        return true
    }

    override func accessibilityIncrement() { select?(1) }
    override func accessibilityDecrement() { select?(-1) }
}
