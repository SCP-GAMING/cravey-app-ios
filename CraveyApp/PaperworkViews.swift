import CraveyCore
import SwiftUI

struct WorkOrderView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Work order").font(.title.weight(.semibold))
                MutedText(text: "Each problem starts with two lines. If the text is longer, the row grows. Tap Speak to dictate a field.")
                HeaderSummary(draft: model.draft)
                ForEach(Array(model.draft.problems.enumerated()), id: \.element.id) { index, problem in
                    FieldCard {
                        rowTitle("Problem \(index + 1)", showRemove: model.draft.problems.count > 1 || problem.hasText) {
                            model.updateDraft { draft in
                                draft.problems.removeAll { $0.id == problem.id }
                                if draft.problems.isEmpty { draft.problems = [ProblemEntry(id: UUID().uuidString)] }
                            }
                        }
                        GrowingField(label: "Complaint / problem", text: problemText(problem.id, \.complaint))
                        GrowingField(label: "Notes", text: problemText(problem.id, \.notes))
                        GrowingField(label: "Solution", text: problemText(problem.id, \.solution))
                    }
                }
                FieldButton(title: "Add another problem", prominent: false, enabled: model.busy == nil) {
                    model.updateDraft { $0.problems.append(ProblemEntry(id: UUID().uuidString)) }
                }
                FieldButton(title: "Save work order PDF", enabled: model.busy == nil, action: model.generateWorkOrder)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Work order PDF")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func problemText(_ id: String, _ keyPath: WritableKeyPath<ProblemEntry, String>) -> Binding<String> {
        Binding(
            get: { model.draft.problems.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in
                model.updateDraft { draft in
                    guard let index = draft.problems.firstIndex(where: { $0.id == id }) else { return }
                    draft.problems[index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}

struct RewriteView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rewrite").font(.title.weight(.semibold))
                MutedText(text: "Use this when the job on paper is not the job in front of you. Tap Speak to dictate a field. Each item prints with room for the part or material, the issue, and measurements.")
                HeaderSummary(draft: model.draft)
                ForEach(Array(model.draft.rewrites.enumerated()), id: \.element.id) { index, item in
                    FieldCard {
                        rowTitle("Item \(index + 1)", showRemove: model.draft.rewrites.count > 1 || item.hasText) {
                            model.updateDraft { draft in
                                draft.rewrites.removeAll { $0.id == item.id }
                                if draft.rewrites.isEmpty { draft.rewrites = [RewriteItem(id: UUID().uuidString)] }
                            }
                        }
                        GrowingField(label: "Part/Material", text: rewriteText(item.id, \.part))
                        GrowingField(label: "Issue/Problem", text: rewriteText(item.id, \.reason))
                        GrowingField(label: "Details/Measurements/Notes", text: rewriteText(item.id, \.details))
                    }
                }
                FieldButton(title: "Add another item", prominent: false, enabled: model.busy == nil) {
                    model.updateDraft { $0.rewrites.append(RewriteItem(id: UUID().uuidString)) }
                }
                FieldButton(title: "Save rewrite PDF", prominent: false, rust: true, enabled: model.busy == nil, action: model.generateRewrite)
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Rewrite PDF")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(FieldColor.navy, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func rewriteText(_ id: String, _ keyPath: WritableKeyPath<RewriteItem, String>) -> Binding<String> {
        Binding(
            get: { model.draft.rewrites.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newValue in
                model.updateDraft { draft in
                    guard let index = draft.rewrites.firstIndex(where: { $0.id == id }) else { return }
                    draft.rewrites[index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}

private struct HeaderSummary: View {
    let draft: JobDraft
    var body: some View {
        let people = [draft.technician1, draft.technician2].filter { !$0.isEmpty }.joined(separator: " · ")
        let lines = [draft.cityState, draft.customerName, people, draft.reportDate].filter { !$0.isEmpty }
        return FieldCard {
            Text(draft.workOrder.isEmpty ? "Work order" : draft.workOrder).fontWeight(.semibold)
            if lines.isEmpty {
                MutedText(text: "Add the city, customer, and technicians on the job screen if you want them on the PDF.")
            } else {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                }
            }
        }
    }
}

private func rowTitle(_ title: String, showRemove: Bool, remove: @escaping () -> Void) -> some View {
    HStack {
        Text(title).font(.title3.weight(.semibold))
        Spacer()
        if showRemove {
            Button("Remove", action: remove)
        }
    }
}

private struct GrowingField: View {
    let label: String
    @Binding var text: String
    @StateObject private var speech = SpeechSession()
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.subheadline.weight(.semibold))
                Spacer()
                Button(speech.listening ? "Stop" : "Speak") {
                    speech.toggle { spoken in
                        text = appendSpoken(current: text, spoken: spoken)
                    } fail: { message in
                        model.notice = message
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            TextField(label, text: $text, axis: .vertical)
                .lineLimit(2...8)
                .textFieldStyle(.roundedBorder)
        }
    }
}
