import SwiftUI

/// Text-only tab bar under a heavy rule; the selected tab is set in black
/// weight over a short bar.
struct PosterTabBar: View {
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let selected = tab.rawValue == selection
                Button { selection = tab.rawValue } label: {
                    VStack(spacing: 5) {
                        Text(tab.title)
                            .font(PosterFont.text(13, selected ? .black : .bold, relativeTo: .caption))
                            .foregroundStyle(selected ? Poster.ink : Poster.inkMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Capsule()
                            .fill(selected ? Poster.ink : .clear)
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
        .background(Poster.cream.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Poster.ink)
                .frame(height: Poster.border)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }
}
