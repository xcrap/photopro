import SwiftUI

struct SectionPicker: View {
    let titles: [String]
    @Binding var selection: Int
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        if typeSize >= .xxLarge {
            menu(start: 0)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if titles.count <= 4 || width == .regular {
            Picker("Section", selection: $selection) {
                options(start: 0)
            }
            .pickerStyle(.segmented)
        } else {
            // Keep the overview and alignments directly reachable on small phones.
            HStack(spacing: 0) {
                ForEach(0..<2, id: \.self) { index in
                    Button { selection = index } label: {
                        segment(titles[index], active: selection == index, isMenu: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == index ? .isSelected : [])
                }
                menu(start: 2)
            }
            // The segments keep a 44 pt touch target while the bar stays slim.
            .padding(.vertical, -9)
            .padding(3)
            .background(.white.opacity(0.105), in: Capsule())
        }
    }

    private func options(start: Int) -> some View {
        ForEach(start..<titles.count, id: \.self) { index in
            Text(titles[index]).tag(index)
        }
    }

    private func menu(start: Int) -> some View {
        Menu {
            ForEach(start..<titles.count, id: \.self) { index in
                Button {
                    selection = index
                } label: {
                    if selection == index {
                        Label(titles[index], systemImage: "checkmark")
                    } else {
                        Text(titles[index])
                    }
                }
            }
        } label: {
            segment(selection >= start ? titles[selection] : "More", active: selection >= start, isMenu: true)
        }
        .accessibilityHint("Choose a section")
        .accessibilityAddTraits(start > 0 && selection >= start ? .isSelected : [])
    }

    private func segment(_ title: String, active: Bool, isMenu: Bool) -> some View {
        HStack(spacing: Theme.spacingXS) {
            Text(title).font(.footnote.weight(.medium)).lineLimit(typeSize >= .xxLarge ? nil : 1).minimumScaleFactor(0.85)
            if isMenu { Image(systemName: "chevron.down").font(.caption.bold()) }
        }
        .foregroundStyle(Theme.foreground)
        .padding(.horizontal, Theme.spacingXS)
        .frame(maxWidth: .infinity, minHeight: typeSize >= .xxLarge ? 44 : 26)
        .background(active ? Color.white.opacity(0.27) : .clear, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
