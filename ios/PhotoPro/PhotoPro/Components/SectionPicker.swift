import SwiftUI

struct SectionPicker: View {
    let titles: [String]
    @Binding var selection: Int
    let accent: Color
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        if typeSize >= .xxLarge {
            menu(start: 0)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if titles.count == 2 || width == .regular {
            Picker("Section", selection: $selection) {
                options(start: 0)
            }
            .pickerStyle(.segmented)
        } else {
            // Keep the overview and alignments directly reachable on small phones.
            HStack(spacing: Theme.spacingXS) {
                ForEach(0..<2, id: \.self) { index in
                    Button { selection = index } label: {
                        segment(titles[index], active: selection == index, isMenu: false)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == index ? .isSelected : [])
                }
                menu(start: 2)
            }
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
    }

    private func segment(_ title: String, active: Bool, isMenu: Bool) -> some View {
        HStack(spacing: Theme.spacingXS) {
            Text(title).font(.subheadline.weight(.semibold))
            if isMenu { Image(systemName: "chevron.down").font(.caption.bold()) }
        }
        .foregroundStyle(active ? Theme.background : accent)
        .padding(.horizontal, Theme.spacingSM)
        .padding(.vertical, Theme.spacingSM)
        .frame(maxWidth: .infinity)
        .background(active ? accent : Theme.secondary.opacity(0.55), in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
