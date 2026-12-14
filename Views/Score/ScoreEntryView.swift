//
//  ScoreEntryView.swift
//  Life@USTC
//
//  Created by TiankaiMa on 2023/1/12.
//

import SwiftUI

struct ScoreEntryView: View {
    let entry: ScoreEntry
    let average: Double

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                course
                Spacer(minLength: 0)
                result
            }
            VStack(alignment: .leading, spacing: 8) {
                course
                result
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var course: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: entry.courseName)
                .font(.headline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { details }
                VStack(alignment: .leading, spacing: 2) { details }
            }
            .font(.subheadline)
            .foregroundStyle(Color.primary.opacity(0.8))
        }
    }

    @ViewBuilder
    private var details: some View {
        if !entry.courseCode.isEmpty {
            Text(verbatim: entry.courseCode)
                .accessibilityLabel(Text("Course code \(entry.courseCode)"))
        }
        Text("Credits \(String(entry.credit))")
    }

    private var result: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 14) { grades }
            VStack(alignment: .leading, spacing: 6) { grades }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var grades: some View {
        let score = entry.score.trimmingCharacters(in: .whitespacesAndNewlines)
        if !score.isEmpty {
            metric("Grade", value: score)
        }
        if let point = entry.gpa {
            metric("Grade point", value: String(format: "%.1f", point))
        } else if score.isEmpty {
            Text("Grade unavailable")
                .font(.subheadline)
        }
    }

    private func metric(_ name: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption)
            Text(verbatim: value).font(.headline.monospacedDigit())
        }
    }

    private var tint: Color {
        guard let point = entry.gpa else { return .secondary }
        if point < 1 { return .red }
        return point >= average ? .cyan : .orange
    }
}
