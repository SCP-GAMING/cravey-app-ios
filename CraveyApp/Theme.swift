import SwiftUI

enum FieldColor {
    static let navy = Color(red: 31 / 255, green: 58 / 255, blue: 77 / 255)
    static let rust = Color(red: 110 / 255, green: 46 / 255, blue: 28 / 255)
    static let manila = Color(red: 243 / 255, green: 239 / 255, blue: 231 / 255)
    static let ink = Color(red: 28 / 255, green: 25 / 255, blue: 21 / 255)
    static let card = Color(red: 255 / 255, green: 252 / 255, blue: 248 / 255)
    static let muted = Color(red: 92 / 255, green: 86 / 255, blue: 76 / 255)
    static let line = Color(red: 221 / 255, green: 212 / 255, blue: 198 / 255)
}

struct FieldButton: View {
    let title: String
    var prominent = true
    var rust = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(prominent ? Color.white : (rust ? FieldColor.rust : FieldColor.navy))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(prominent ? (rust ? FieldColor.rust : FieldColor.navy) : Color.clear)
                    if !prominent {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(rust ? FieldColor.rust : FieldColor.navy, lineWidth: 1.5)
                    }
                }
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.38)
        .disabled(!enabled)
    }
}

struct FieldCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(FieldColor.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(FieldColor.line))
    }
}

struct MutedText: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(FieldColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(FieldColor.navy)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }
}
