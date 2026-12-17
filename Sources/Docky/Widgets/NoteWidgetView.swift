import DockyCore
import SwiftUI

/// Ein Notizzettel. Klassisch auf farbigem Papier, in „Instrument“ in Tinte auf der Kachel.
struct NoteWidgetView: View {
    let options: NoteOptions
    let size: CGFloat
    let isPreview: Bool
    let design: WidgetDesign

    var body: some View {
        let isSample = isPreview && options.isEmpty
        let text = isSample ? String(localized: "note.sample", bundle: .docky) : options.text
        Group {
            if options.isEmpty, !isSample {
                TileNotice(
                    symbol: "square.and.pencil", text: String(localized: "note.write", bundle: .docky),
                    size: size, isWide: options.style == .wide, design: design
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text(verbatim: text)
                    .font(.system(
                        size: size * (options.style == .wide ? 0.165 : 0.14), weight: .medium,
                        design: design == .classic ? .rounded : .default
                    ))
                    .lineLimit(options.style == .wide ? 4 : 5)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(size * 0.13)
            }
        }
        .foregroundStyle(design == .classic ? AnyShapeStyle(Color.black.opacity(0.82)) : AnyShapeStyle(.instrument(.ink)))
        .background { if design == .classic { Color(options.color.rgba) } }
    }
}

struct NoteEditor: View {
    let options: Binding<NoteOptions>
    let design: WidgetDesign

    var body: some View {
        TileStylePicker(style: options.style)
        Section {
            TextEditor(text: options.text)
                .font(.body)
                .frame(minHeight: 110)
            if design == .classic {
                Picker(selection: options.color) {
                    ForEach(NoteColor.allCases, id: \.self) { color in
                        Text(verbatim: Self.name(color)).tag(color)
                    }
                } label: {
                    Text("note.color", bundle: .docky)
                }
            }
        } header: {
            Text("widget.note", bundle: .docky)
        }
    }

    private static func name(_ color: NoteColor) -> String {
        switch color {
        case .yellow: String(localized: "note.yellow", bundle: .docky)
        case .pink: String(localized: "note.pink", bundle: .docky)
        case .blue: String(localized: "note.blue", bundle: .docky)
        case .green: String(localized: "note.green", bundle: .docky)
        case .gray: String(localized: "note.gray", bundle: .docky)
        }
    }
}
