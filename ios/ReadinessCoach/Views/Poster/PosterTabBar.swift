import SwiftUI

/// Text-only tab bar under a heavy rule; the selected tab is set in black
/// weight over a short bar. Cream on Poster screens, dark on the rest.
struct PosterTabBar: View {
    @Binding var selection: Int
    let poster: Bool

    private var foreground: Color { poster ? Poster.ink : Palette.textPrimary }
    private var muted: Color { poster ? Poster.inkMuted : Palette.textTertiary }
    private var background: Color { poster ? Poster.cream : Palette.canvas }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab.rawValue == selection
                Button { selection = tab.rawValue } label: {
                    VStack(spacing: 5) {
                        Text(tab.title)
                            .font(PosterFont.text(13, selected ? .black : .bold, relativeTo: .caption))
                            .foregroundStyle(selected ? foreground : muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Capsule()
                            .fill(selected ? foreground : .clear)
                            .frame(width: 22, height: 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityValue("Tab \(tab.rawValue + 1) of \(AppTab.allCases.count)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 4)
        .background(background.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(poster ? Poster.ink : Palette.hairline)
                .frame(height: poster ? Poster.border : 1)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}
