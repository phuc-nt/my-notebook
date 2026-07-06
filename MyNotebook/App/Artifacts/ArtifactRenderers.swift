import SwiftUI
import Charts
import ArtifactKit

/// Minimal functional renderers for each artifact kind. Full-polish canvas/charts are deferred
/// (plan 7b); these display every artifact correctly and make the quiz interactive.

struct SummaryArtifactView: View {
    let markdown: String
    var body: some View {
        ScrollView {
            Text((try? AttributedString(markdown: markdown,
                options: .init(interpretedSyntax: .full))) ?? AttributedString(markdown))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding()
        }
    }
}

struct FlashcardsDeckView: View {
    let payload: FlashcardsPayload
    @State private var index = 0
    @State private var showAnswer = false
    var body: some View {
        VStack(spacing: 16) {
            if payload.cards.isEmpty { Text("Không có thẻ nào.") }
            else {
                let card = payload.cards[index]
                VStack(spacing: 12) {
                    Text(showAnswer ? "Đáp án" : "Câu hỏi").font(.caption).foregroundStyle(.secondary)
                    Text(showAnswer ? card.answer : card.question).font(.title3).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .padding().background(RoundedRectangle(cornerRadius: 14).fill(Color.secondary.opacity(0.1)))
                .onTapGesture { withAnimation { showAnswer.toggle() } }

                HStack {
                    Button("Trước") { showAnswer = false; index = max(0, index - 1) }.disabled(index == 0)
                    Spacer()
                    Text("\(index + 1)/\(payload.cards.count)").font(.caption)
                    Spacer()
                    Button("Sau") { showAnswer = false; index = min(payload.cards.count - 1, index + 1) }
                        .disabled(index >= payload.cards.count - 1)
                }
            }
        }.padding()
    }
}

struct QuizPlayerView: View {
    let payload: QuizPayload
    /// Persist best score via a callback so the store layer owns persistence.
    var onFinish: (Int) -> Void = { _ in }
    @State private var index = 0
    @State private var selected: Int? = nil
    @State private var score = 0
    @State private var finished = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if finished {
                ContentUnavailableView("Hoàn thành", systemImage: "checkmark.seal.fill",
                    description: Text("Điểm: \(score)/\(payload.questions.count)"))
            } else if payload.questions.indices.contains(index) {
                let q = payload.questions[index]
                Text("Câu \(index + 1)/\(payload.questions.count)").font(.caption).foregroundStyle(.secondary)
                Text(q.prompt).font(.headline)
                ForEach(Array(q.options.enumerated()), id: \.offset) { i, opt in
                    Button {
                        if selected == nil { selected = i; if i == q.correctIndex { score += 1 } }
                    } label: {
                        HStack {
                            Text(opt); Spacer()
                            if selected != nil {
                                if i == q.correctIndex { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                else if i == selected { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
                            }
                        }
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(optionColor(i, correct: q.correctIndex)))
                    }.buttonStyle(.plain).disabled(selected != nil)
                }
                if selected != nil {
                    Text(q.explanation).font(.callout).foregroundStyle(.secondary).padding(.top, 4)
                    Button(index + 1 < payload.questions.count ? "Câu tiếp" : "Xem kết quả") {
                        if index + 1 < payload.questions.count { index += 1; selected = nil }
                        else { finished = true; onFinish(score) }
                    }.buttonStyle(.borderedProminent)
                }
            }
            Spacer()
        }.padding()
    }

    private func optionColor(_ i: Int, correct: Int) -> Color {
        guard selected != nil else { return Color.secondary.opacity(0.1) }
        if i == correct { return Color.green.opacity(0.2) }
        if i == selected { return Color.red.opacity(0.2) }
        return Color.secondary.opacity(0.1)
    }
}

struct MindmapTreeView: View {
    let root: MindmapNode
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            nodeView(root, level: 0).padding()
        }
    }
    private func nodeView(_ node: MindmapNode, level: Int) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 4) {
                Text(node.label)
                    .font(level == 0 ? .headline : .body)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(max(0.05, 0.15 - Double(level) * 0.03))))
                ForEach(Array(node.children.enumerated()), id: \.offset) { _, child in
                    nodeView(child, level: level + 1).padding(.leading, 20)
                }
            }
        )
    }
}

struct InfographicRenderView: View {
    let payload: InfographicPayload
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(payload.title).font(.largeTitle.bold())
                ForEach(Array(payload.sections.enumerated()), id: \.offset) { _, section in
                    sectionView(section)
                }
            }.padding()
        }
    }

    @ViewBuilder private func sectionView(_ s: InfographicSection) -> some View {
        switch s {
        case let .hero(title, subtitle, badge):
            VStack(alignment: .leading) {
                if let badge { Text(badge).font(.caption).padding(4).background(Capsule().fill(Color.accentColor.opacity(0.2))) }
                Text(title).font(.title2.bold())
                if let subtitle { Text(subtitle).foregroundStyle(.secondary) }
            }
        case let .stats(heading, items):
            sectionCard(heading) {
                HStack { ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    VStack { Text(it.value).font(.title.bold()); Text(it.label).font(.caption) }.frame(maxWidth: .infinity)
                } }
            }
        case let .keypoints(heading, items):
            sectionCard(heading) {
                VStack(alignment: .leading, spacing: 8) { ForEach(Array(items.enumerated()), id: \.offset) { _, k in
                    HStack(alignment: .top) {
                        if let icon = k.icon { Image(systemName: icon).foregroundStyle(Color.accentColor) }
                        VStack(alignment: .leading) { Text(k.title).bold(); Text(k.body).font(.callout) }
                    }
                } }
            }
        case let .steps(heading, items):
            sectionCard(heading) {
                VStack(alignment: .leading, spacing: 6) { ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    HStack(alignment: .top) { Text("\(i+1).").bold(); VStack(alignment: .leading) { Text(it.title).bold(); Text(it.body).font(.callout) } }
                } }
            }
        case let .timeline(heading, items):
            sectionCard(heading) {
                VStack(alignment: .leading, spacing: 6) { ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    VStack(alignment: .leading) { if let d = it.date { Text(d).font(.caption).bold() }; Text(it.title).bold(); Text(it.body).font(.callout) }
                } }
            }
        case let .comparison(heading, cols, rows):
            sectionCard(heading) {
                VStack(alignment: .leading) {
                    HStack { Text("").frame(width: 80, alignment: .leading); ForEach(cols, id: \.self) { Text($0).bold().frame(maxWidth: .infinity) } }
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        HStack { Text(r.attribute).frame(width: 80, alignment: .leading); ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in Text(v).frame(maxWidth: .infinity) } }
                    }
                }
            }
        case let .proscons(heading, pl, cl, pros, cons):
            sectionCard(heading) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading) { Text(pl ?? "Ưu điểm").bold(); ForEach(pros, id: \.self) { Text("+ \($0)").font(.callout) } }
                    VStack(alignment: .leading) { Text(cl ?? "Nhược điểm").bold(); ForEach(cons, id: \.self) { Text("– \($0)").font(.callout) } }
                }
            }
        case let .definitions(heading, items):
            sectionCard(heading) {
                VStack(alignment: .leading, spacing: 6) { ForEach(Array(items.enumerated()), id: \.offset) { _, d in
                    VStack(alignment: .leading) { Text(d.term).bold(); Text(d.definition).font(.callout) } } }
            }
        case let .flashcards(heading, items):
            sectionCard(heading) {
                VStack(alignment: .leading, spacing: 6) { ForEach(Array(items.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading) { Text("Q: \(f.question)").bold(); Text("A: \(f.answer)").font(.callout) } } }
            }
        case let .callout(tone, title, body):
            VStack(alignment: .leading) { if let title { Text(title).bold() }; Text(body) }
                .padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(calloutColor(tone)))
        case let .chart(heading, chartType, _, yLabel, series):
            sectionCard(heading) { chartView(chartType, series: series, yLabel: yLabel) }
        }
    }

    @ViewBuilder private func chartView(_ type: ChartType, series: [ChartSeries], yLabel: String?) -> some View {
        Chart {
            ForEach(Array(series.enumerated()), id: \.offset) { _, s in
                ForEach(Array(s.points.enumerated()), id: \.offset) { _, p in
                    switch type {
                    case .bar, .pie:  // Swift Charts pie clamped to bar per plan (§8 area→line too)
                        BarMark(x: .value("x", p.x), y: .value(yLabel ?? "y", p.y))
                            .foregroundStyle(by: .value("series", s.name))
                    case .line, .area:
                        LineMark(x: .value("x", p.x), y: .value(yLabel ?? "y", p.y))
                            .foregroundStyle(by: .value("series", s.name))
                    }
                }
            }
        }.frame(height: 200)
    }

    @ViewBuilder private func sectionCard<Content: View>(_ heading: String?, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let heading { Text(heading).font(.headline) }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }

    private func calloutColor(_ tone: CalloutTone) -> Color {
        switch tone {
        case .info: return .blue.opacity(0.15)
        case .success: return .green.opacity(0.15)
        case .warning: return .orange.opacity(0.15)
        case .danger: return .red.opacity(0.15)
        }
    }
}
