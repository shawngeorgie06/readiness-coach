import SwiftUI

/// The Poster redesign (docs/design/poster): paper, ink type, one cobalt
/// chart block and tomato for what needs attention.
enum Poster {
    static let paper = Color.adaptive(light: 0xFDF6EC, dark: 0x17171C)
    static let ink = Color.adaptive(light: 0x101014, dark: 0xFDF6EC)

    // Brand fills retain their contrast as the surrounding paper changes.
    static let onCobalt = Color(hex: 0xFDF6EC)
    static let onTomato = Color(hex: 0x101014)
    static let cobalt = Color(hex: 0x2E4BFF)
    static let tomato = Color(hex: 0xFF4D2E)
    /// Tomato for text and thin marks on paper: darker in light mode so small
    /// type keeps 4.5:1 against cream.
    static let tomatoText = Color.adaptive(light: 0xC23A1F, dark: 0xFF4D2E)
    /// Cobalt for text and links on paper: lighter in dark mode for the same reason.
    static let cobaltText = Color.adaptive(light: 0x2E4BFF, dark: 0x9CA9FF)
    /// Captions and supporting copy on paper.
    static let inkSoft = Color.adaptive(light: 0x4A4A52, dark: 0xC9C3BB)
    /// Inactive tab labels.
    static let inkMuted = Color.adaptive(light: 0x6A6A72, dark: 0xAAA4A0)

    /// Heavy outline on blocks, cards, tags and the main button.
    static let border: CGFloat = 2.5
    /// Rule between list rows.
    static let rule: CGFloat = 2
    static let radius: CGFloat = 14
    /// The main button's hard shadow sits this far down and right.
    static let shadowOffset: CGFloat = 5
}

/// Archivo Black for headlines and numbers; static Archivo instances for the rest.
/// Every size scales with Dynamic Type from the text style it stands in for.
enum PosterFont {
    enum Weight: String, CaseIterable {
        case medium = "ArchivoRoman-Medium"
        case bold = "ArchivoRoman-Bold"
        case extraBold = "ArchivoRoman-ExtraBold"
        case black = "ArchivoRoman-Black"
    }

    static let displayName = "ArchivoBlack-Regular"

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(displayName, size: size, relativeTo: style)
    }

    static func text(_ size: CGFloat, _ weight: Weight, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    /// The small uppercase label above sections (`.lab` in the mockups).
    static let label = text(11, .extraBold, relativeTo: .caption)

    /// Archivo at the size of a system text style, scaling with it. For running
    /// copy and controls that used the system styles before the Poster redesign.
    static func ui(_ style: Font.TextStyle, _ weight: Weight = .medium) -> Font {
        text(size(of: style), weight, relativeTo: style)
    }

    private static func size(of style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 16
        case .callout: return 15
        case .subheadline: return 14
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 16
        }
    }
}

// MARK: - Ink tones

/// Colors used by status lines, notices and loading placeholders.
struct InkTones: Equatable {
    var primary: Color
    var secondary: Color
    var tertiary: Color
    var accent: Color
    var rule: Color
    var warn: Color
    /// Warning text uses ink, with the icon in tomato.
    var warnText: Color
    /// Skeleton placeholders.
    var track: Color

    static let poster = InkTones(
        primary: Poster.ink, secondary: Poster.inkSoft, tertiary: Poster.inkSoft,
        accent: Poster.ink, rule: Poster.ink, warn: Poster.tomato, warnText: Poster.ink, track: Poster.ink.opacity(0.08)
    )
}

private struct InkTonesKey: EnvironmentKey {
    static let defaultValue = InkTones.poster
}

extension EnvironmentValues {
    var inkTones: InkTones {
        get { self[InkTonesKey.self] }
        set { self[InkTonesKey.self] = newValue }
    }
}

// MARK: - Components

/// Uppercase tracked label (`.lab`).
struct PosterLabel: View {
    let text: String
    var color = Poster.ink

    init(_ text: String, color: Color = Poster.ink) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(PosterFont.label)
            .tracking(0.66)
            .foregroundStyle(color)
    }
}

/// In-content title that can grow independently of the navigation bar.
struct PosterPageTitle: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .font(PosterFont.display(36, relativeTo: .largeTitle))
            .foregroundStyle(Poster.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// An uppercase headline, one line per string, with one line on a tilted
/// tomato box: the middle one unless told otherwise.
struct PosterHeadline: View {
    let lines: [String]
    let highlight: Int
    let spoken: String
    var size: CGFloat = 52

    init(lead: String, highlight: String, tail: String, size: CGFloat = 52) {
        self.init(lines: [lead, highlight, tail], highlight: 1, spoken: "\(lead) \(highlight) \(tail)", size: size)
    }

    init(lines: [String], highlight: Int, spoken: String, size: CGFloat = 52) {
        self.lines = lines
        self.highlight = highlight
        self.spoken = spoken
        self.size = size
    }

    var body: some View {
        // The words rise in, then the tomato box sweeps on behind its line.
        PosterEntrance(duration: PosterMotion.headlineDuration) { progress in
            PosterHeadlineLines(lines: lines, highlight: highlight, size: size, progress: progress)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The headline's lines at a point in its entrance.
private struct PosterHeadlineLines: View, Animatable {
    let lines: [String]
    let highlight: Int
    let size: CGFloat
    var progress: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    /// One line per word group, shrinking to fit; at accessibility sizes the
    /// lines wrap instead so the type keeps growing.
    private var lineLimit: Int? { typeSize.isAccessibilitySize ? nil : 1 }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let total = PosterMotion.headlineDuration
        let rise = PosterMotion.easeOut(PosterMotion.window(progress, start: 0, length: 0.38, of: total))
        let shown = PosterMotion.easeOut(PosterMotion.window(progress, start: 0, length: 0.3, of: total))
        let sweep = PosterMotion.easeOut(PosterMotion.window(
            progress, start: PosterMotion.sweepDelay, length: PosterMotion.sweepDuration, of: total
        ))
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, text in
                if index == highlight {
                    // The word rises in ink with the other lines; the box sweeps
                    // on behind it, turning the letters it covers dark.
                    highlighted(text, color: Poster.ink)
                        .opacity(sweep < 1 ? 1 : 0)
                        .overlay {
                            highlighted(text, color: Poster.onTomato)
                                .mask { Rectangle().scaleEffect(x: sweep, y: 1, anchor: .leading) }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1)
                        .background {
                            Rectangle().fill(Poster.tomato)
                                .overlay(Rectangle().strokeBorder(Poster.ink, lineWidth: Poster.border))
                                .scaleEffect(x: sweep, y: 1, anchor: .leading)
                        }
                        .rotationEffect(.degrees(-3))
                        .padding(.vertical, 4)
                } else {
                    line(text)
                }
            }
        }
        .opacity(shown)
        .offset(y: 14 * (1 - rise))
    }

    private func highlighted(_ text: String, color: Color) -> some View {
        Text(text.uppercased())
            .font(PosterFont.display(size, relativeTo: .largeTitle))
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ text: String) -> some View {
        Text(text.uppercased())
            .font(PosterFont.display(size, relativeTo: .largeTitle))
            .foregroundStyle(Poster.ink)
            .lineLimit(lineLimit)
            .minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, -size * 0.04)
    }
}

/// The one round sticker per screen: a cobalt disc tilted 4°.
struct PosterSticker: View {
    let top: String
    let value: String
    let bottom: String
    @ScaledMetric(relativeTo: .title) private var diameter: CGFloat = 86
    /// `diameter` reads the size outside the cap below, so it stops growing there too.
    private var size: CGFloat { min(diameter, 120) }
    /// Where the slap is kept: pass one when the sticker can move between
    /// views (a button and a plain sticker) so it doesn't slap again.
    private let entrance: Binding<Double>?
    @State private var ownEntrance: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(top: String, value: String, bottom: String, entrance: Binding<Double>? = nil) {
        self.top = top
        self.value = value
        self.bottom = bottom
        self.entrance = entrance
    }

    var body: some View {
        // Slaps on a little too big and too tilted, then settles at 4°.
        let progress = entrance ?? $ownEntrance
        disc.modifier(PosterSlapEffect(progress: reduceMotion ? 1 : progress.wrappedValue))
            .opacity(reduceMotion ? progress.wrappedValue : 1)
            .posterEntrance(progress, duration: PosterMotion.slapDuration, delay: PosterMotion.slapDelay)
        // Past this the labels reach the disc's narrow top and bottom; callers
        // give the sticker an accessibility label with the full value.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var disc: some View {
        VStack(spacing: 0) {
            Text(top.uppercased()).font(PosterFont.text(9, .extraBold, relativeTo: .caption2)).tracking(0.6)
                .lineLimit(1).minimumScaleFactor(0.4)
            Text(value).font(PosterFont.display(34, relativeTo: .title)).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : PosterMotion.roll, value: value)
            Text(bottom.uppercased()).font(PosterFont.text(9, .extraBold, relativeTo: .caption2)).tracking(0.6)
                .lineLimit(1).minimumScaleFactor(0.4)
        }
        .foregroundStyle(Poster.onCobalt)
        // The labels sit near the top and bottom of the disc, where it is narrowest.
        .frame(maxWidth: size * 0.66, maxHeight: size * 0.8)
        .frame(width: size, height: size)
        .background(Poster.cobalt, in: Circle())
        .overlay(Circle().strokeBorder(Poster.ink, lineWidth: Poster.border))
    }
}

/// A status pill (`.tag`); `alarm` fills it tomato.
struct PosterTag: View {
    let text: String
    var alarm = false

    var body: some View {
        Text(text.uppercased())
            .font(PosterFont.text(9.5, .extraBold, relativeTo: .caption2))
            .tracking(0.6)
            .foregroundStyle(alarm ? Poster.onTomato : Poster.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(alarm ? Poster.tomato : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Poster.ink, lineWidth: Poster.rule))
    }
}

/// The main action: tomato, ink outline, hard 5/5 ink shadow. One per screen.
/// Pressing sinks it into the shadow, which disappears; it springs back on
/// release. Under Reduced Motion it dims instead of moving.
struct PosterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PosterButtonBody(label: configuration.label, pressed: configuration.isPressed)
    }
}

private struct PosterButtonBody: View {
    let label: ButtonStyleConfiguration.Label
    let pressed: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sink: CGFloat = pressed && !reduceMotion ? Poster.shadowOffset : 0
        label
            .font(PosterFont.text(16, .black, relativeTo: .headline))
            .foregroundStyle(isEnabled ? Poster.onTomato : Poster.inkMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(isEnabled ? Poster.tomato : Poster.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isEnabled ? Poster.ink : Poster.inkMuted, lineWidth: Poster.border))
            .opacity(pressed && reduceMotion ? 0.8 : 1)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isEnabled ? Poster.onTomato : .clear)
                    .offset(x: Poster.shadowOffset - sink, y: Poster.shadowOffset - sink)
            )
            .offset(x: sink, y: sink)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(reduceMotion ? PosterMotion.fade : (pressed ? PosterMotion.press : PosterMotion.release), value: pressed)
    }
}

/// Underlined text link (`.lnk`), e.g. "History →".
struct PosterLinkStyle: ButtonStyle {
    var color = Poster.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PosterFont.text(14, .bold, relativeTo: .subheadline))
            .underline()
            .foregroundStyle(color)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .frame(minHeight: Space.target)
            .contentShape(Rectangle())
    }
}

/// Something on the left and a link on the right; stacks them when large text
/// would otherwise break words.
struct PosterSplitRow<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                leading
                Spacer(minLength: 8)
                trailing
            }
            VStack(alignment: .leading, spacing: 0) {
                leading
                trailing
            }
        }
    }
}

/// The round outlined close button in sheet headers.
struct PosterCloseButton: View {
    let label: String
    let action: () -> Void

    init(_ label: String = "Close", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(PosterFont.ui(.subheadline, .black))
                .foregroundStyle(Poster.ink)
                .frame(width: 36, height: 36)
                .overlay(Circle().strokeBorder(Poster.ink, lineWidth: Poster.rule))
                .frame(minWidth: Space.target, minHeight: Space.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A secondary action: paper with an ink outline and no shadow.
struct PosterOutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PosterFont.text(16, .extraBold, relativeTo: .headline))
            .foregroundStyle(isEnabled ? Poster.ink : Poster.inkMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(configuration.isPressed ? Poster.ink.opacity(0.08) : Poster.paper,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isEnabled ? Poster.ink : Poster.inkMuted, lineWidth: Poster.border))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A suggestion or filter chip: Archivo on paper in a 2pt ink capsule; `selected` fills it ink.
struct PosterChipStyle: ButtonStyle {
    var selected = false
    var horizontalPadding: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PosterFont.ui(.subheadline, .bold))
            .foregroundStyle(selected ? Poster.paper : Poster.ink)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 9)
            .frame(minHeight: Space.target)
            .background(selected ? Poster.ink : (configuration.isPressed ? Poster.ink.opacity(0.08) : Poster.paper), in: shape)
            .overlay(shape.strokeBorder(Poster.ink, lineWidth: Poster.rule))
            .contentShape(shape)
    }

    /// Rounded rather than a capsule so wrapped lines at large text sizes keep clear of the ends.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
    }
}

/// A full-width rule in ink.
struct PosterRule: View {
    var weight = Poster.rule
    var color = Poster.ink

    var body: some View {
        Rectangle().fill(color).frame(height: weight).accessibilityHidden(true)
    }
}

extension View {
    /// The outlined card (`.card` / `.plan`).
    func posterCard() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Poster.paper, in: RoundedRectangle(cornerRadius: Poster.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Poster.radius, style: .continuous).strokeBorder(Poster.ink, lineWidth: Poster.border))
    }

    /// A text input's box: paper inside a heavy ink outline.
    func posterField(radius: CGFloat = Poster.radius) -> some View {
        background(Poster.paper, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Poster.ink, lineWidth: Poster.border))
    }

    /// The cobalt chart block (`.blk`).
    func posterBlock() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Poster.cobalt, in: RoundedRectangle(cornerRadius: Poster.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Poster.radius, style: .continuous).strokeBorder(Poster.ink, lineWidth: Poster.border))
    }
}
