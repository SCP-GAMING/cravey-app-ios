import CraveyCore
import SwiftUI
import UIKit

struct ChecklistView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Checklist").font(.title.weight(.semibold))
                Text(checklistProgress(model.checklist))
                    .font(.title3.weight(.semibold))
                if !model.checklist.isEmpty {
                    ProgressView(value: Double(model.checklist.filter(\.done).count), total: Double(model.checklist.count))
                        .tint(FieldColor.navy)
                }
                MutedText(text: "Type a task or tap Speak, then Add. Checked items stay in this job folder on the phone.")
                GrowingField(label: "New item", text: $draft)
                FieldButton(title: "Add", enabled: model.busy == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    model.addChecklistItem(draft)
                    draft = ""
                }
                ForEach(model.checklist) { item in
                    CheckRow(
                        text: item.text,
                        checked: item.done,
                        mark: "Mark done",
                        onToggle: { model.toggleChecklist(item.id) },
                        onText: { model.updateChecklistText(item.id, $0) },
                        onRemove: { model.removeChecklistItem(item.id) }
                    )
                }
                FieldButton(title: "Save checklist PDF", enabled: model.busy == nil, action: model.generateChecklist)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Checklist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

struct MaterialsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draft = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Materials").font(.title.weight(.semibold))
                Text(materialsProgress(model.materials))
                    .font(.title3.weight(.semibold))
                if !model.materials.items.isEmpty {
                    ProgressView(value: Double(model.materials.items.filter(\.picked).count), total: Double(model.materials.items.count))
                        .tint(FieldColor.navy)
                }
                MutedText(text: "Type a part or tap Speak, then Add. Check it off when you pick it up. This list stays in the job folder.")
                GrowingField(label: "New material", text: $draft)
                FieldButton(title: "Add", enabled: model.busy == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    model.addMaterialItem(draft)
                    draft = ""
                }
                ForEach(model.materials.items) { item in
                    CheckRow(
                        text: item.text,
                        checked: item.picked,
                        mark: "Picked up",
                        onToggle: { model.toggleMaterial(item.id) },
                        onText: { model.updateMaterialText(item.id, $0) },
                        onRemove: { model.removeMaterialItem(item.id) }
                    )
                }
                Text("Special notes").font(.title3.weight(.semibold))
                GrowingField(label: "Special notes", text: notes)
                FieldButton(title: "Save materials PDF", enabled: model.busy == nil, action: model.generateMaterials)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Materials")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var notes: Binding<String> {
        Binding(get: { model.materials.notes }, set: { model.updateMaterialNotes($0) })
    }
}

private struct CheckRow: View {
    @EnvironmentObject private var model: AppModel
    let text: String
    let checked: Bool
    let mark: String
    let onToggle: () -> Void
    let onText: (String) -> Void
    let onRemove: () -> Void

    var body: some View {
        FieldCard {
            HStack(alignment: .center, spacing: 8) {
                Button(action: onToggle) {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.title)
                        .frame(width: 48, height: 48)
                        .foregroundStyle(FieldColor.navy)
                }
                .accessibilityLabel(mark)
                .disabled(model.busy != nil)
                TextField("Item", text: Binding(get: { text }, set: onText), axis: .vertical)
                    .lineLimit(1...6)
                    .disabled(model.busy != nil)
            }
            Button("Remove", action: onRemove)
                .disabled(model.busy != nil)
        }
    }
}

struct SignatureView: View {
    @EnvironmentObject private var model: AppModel
    @State private var step = SignatureStep.client
    @State private var clientImage: UIImage?
    @State private var lines: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var padSize = CGSize(width: 1200, height: 500)

    var body: some View {
        VStack(spacing: 12) {
            Text(step.title)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            SignaturePad(lines: lines, current: current) { point in
                current.append(point)
            } ended: {
                if current.count > 1 { lines.append(current) }
                current = []
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(FieldColor.line))
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: PadSizeKey.self, value: proxy.size)
                }
            }
            .onPreferenceChange(PadSizeKey.self) { padSize = $0 }
            HStack(spacing: 12) {
                FieldButton(title: "Clear", prominent: false, enabled: model.busy == nil) {
                    lines = []
                    current = []
                }
                FieldButton(title: step.confirm, enabled: model.busy == nil && !lines.isEmpty, action: confirm)
            }
        }
        .padding(16)
        .background(FieldColor.manila)
        .navigationTitle("Signatures")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            model.hidesCompanyLine = true
            OrientationLock.landscape()
        }
        .onDisappear {
            model.hidesCompanyLine = false
            OrientationLock.unlock()
        }
    }

    private func confirm() {
        if current.count > 1 { lines.append(current) }
        current = []
        let image = SignaturePad.render(lines: lines, from: padSize)
        switch step {
        case .client:
            clientImage = image
            lines = []
            current = []
            step = .technician
        case .technician:
            guard let clientImage else { return }
            model.saveSignatures(client: clientImage, technician: image)
        }
    }
}

private enum SignatureStep {
    case client
    case technician

    var title: String {
        switch self {
        case .client: return "Client Signature – Verify work was completed"
        case .technician: return "Technician Signature"
        }
    }

    var confirm: String {
        switch self {
        case .client: return "Confirm Client Signature"
        case .technician: return "Confirm"
        }
    }
}

private struct SignaturePad: View {
    let lines: [[CGPoint]]
    let current: [CGPoint]
    let moved: (CGPoint) -> Void
    let ended: () -> Void

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, _ in
                stroke(lines + (current.isEmpty ? [] : [current]), in: context)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in moved(value.location) }
                    .onEnded { _ in ended() }
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stroke(_ strokes: [[CGPoint]], in context: GraphicsContext) {
        for stroke in strokes where stroke.count > 1 {
            var path = Path()
            path.move(to: stroke[0])
            for point in stroke.dropFirst() {
                path.addLine(to: point)
            }
            context.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
        }
    }

    static func render(lines: [[CGPoint]], from source: CGSize) -> UIImage {
        let size = CGSize(width: max(source.width, 1) * 2, height: max(source.height, 1) * 2)
        let scaleX = size.width / max(source.width, 1)
        let scaleY = size.height / max(source.height, 1)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.setStrokeColor(UIColor.black.cgColor)
            ctx.cgContext.setLineWidth(5.5)
            ctx.cgContext.setLineCap(.round)
            ctx.cgContext.setLineJoin(.round)
            for stroke in lines where stroke.count > 1 {
                ctx.cgContext.beginPath()
                let first = CGPoint(x: stroke[0].x * scaleX, y: stroke[0].y * scaleY)
                ctx.cgContext.move(to: first)
                for point in stroke.dropFirst() {
                    ctx.cgContext.addLine(to: CGPoint(x: point.x * scaleX, y: point.y * scaleY))
                }
                ctx.cgContext.strokePath()
            }
        }
    }
}

private struct PadSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

enum OrientationLock {
    static func landscape() {
        request(.landscape)
    }

    static func unlock() {
        request(.portrait)
    }

    private static func request(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.orientation = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        scene.requestGeometryUpdate(preferences)
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}
