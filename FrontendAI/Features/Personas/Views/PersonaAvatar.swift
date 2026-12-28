import SwiftUI

struct PersonaAvatar: View {
    private let initials: String
    private let tint: Color
    private let data: Data?
    private let size: CGFloat

    init(_ persona: PersonaModel?, size: CGFloat) {
        self.init(name: persona?.name ?? "", data: persona?.avatarData, size: size)
    }

    init(name: String, data: Data?, size: CGFloat) {
        self.data = data
        self.size = size
        initials = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
            .map { String($0).uppercased() }.joined()
        // Keep the monogram color consistent in the editor and every picker.
        let colors: [Color] = [.blue, .teal, .orange, .indigo, .pink, .purple, .cyan]
        let index = name.lowercased().utf8.reduce(0) { ($0 * 13 + Int($1)) % colors.count }
        tint = initials.isEmpty ? .blue : colors[index]
    }

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if initials.isEmpty {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.48, weight: .medium))
            } else {
                Text(verbatim: initials)
                    .font(.system(size: size * 0.4, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(LinearGradient(
            colors: [tint.mix(with: .white, by: 0.22), tint.mix(with: .black, by: 0.18)],
            startPoint: .top, endPoint: .bottom
        ))
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}
