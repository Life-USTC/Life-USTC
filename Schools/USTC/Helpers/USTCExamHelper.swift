//
//  USTCExamDelegate.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/24.
//

import Foundation

struct USTCExamSchedule {
    let day: Date
    let clock: ExamClock

    init?(_ value: String) {
        // Isolate the date before reading clocks. A start-only row can otherwise
        // turn its month and day into a second, invented time.
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = text.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard date.map(\.count) == [4, 2, 2],
              let year = Int(date[0]), let month = Int(date[1]), let day = Int(date[2]) else { return nil }
        let calendar = ProductCalendar.calendar
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: calendar), let campusDay = calendar.date(from: components) else { return nil }
        self.day = campusDay

        let fields = text.dropFirst(10).split(maxSplits: 1, omittingEmptySubsequences: false) {
            "-–—~～至".contains($0)
        }
        clock = ExamClock(start: Self.time(fields.first), end: Self.time(fields.dropFirst().first))
    }

    private static func time(_ field: Substring?) -> Int? {
        guard let value = field?.split(whereSeparator: \.isWhitespace).last else { return nil }
        let parts = value.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "：" }
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return hour * 100 + minute
    }
}

extension USTCSchool {
    @MainActor
    static func updateExam() async throws {
        if SwiftDataStack.isPresentingDemo { return }

        // Prefer server data when authenticated
        if ServerClient.shared.isAuthenticated {
            AppLogger.logger(for: "USTCExam").info("Using server for exam update")
            try await ServerDataProvider.updateExams()
            return
        }

        // Fall back to legacy USTC scraping
        AppLogger.logger(for: "USTCExam").info("Using USTC scraping for exam update")
        try await updateExamFromUSTC()
    }

    @MainActor
    static func updateExamFromUSTC() async throws {
        @LoginClient(.ustcAAS) var ustcAASClient: USTCAASClient

        if try await !_ustcAASClient.requireLogin() {
            throw BaseError.runtimeError("UstcUgAAS Not logined")
        }

        let exams = try await USTCAASService().fetchExams()
        for examData in exams {
            guard let schedule = USTCExamSchedule(examData.dateTime) else { continue }
            let start = schedule.clock.startDate(on: schedule.day)
            let completion = schedule.clock.completion(on: schedule.day)

            let lessonCode = examData.lessonCode
            let courseName = examData.courseName
            let typeName = examData.examType

            try SwiftDataStack.modelContext.upsert(
                predicate: #Predicate<Exam> {
                    $0.lessonCode == lessonCode && $0.courseName == courseName && $0.typeName == typeName
                },
                update: { exam in
                    exam.startDate = start ?? schedule.day
                    exam.endDate = completion
                    exam.hasStartTime = start != nil
                    exam.hasEndTime = schedule.clock.end != nil
                    exam.classRoomName = examData.roomName
                    exam.classRoomBuildingName = examData.buildingName
                    exam.classRoomDistrict = examData.district
                    exam.detailText = examData.detail
                },
                create: {
                    Exam(
                        lessonCode: lessonCode,
                        courseName: courseName,
                        typeName: typeName,
                        startDate: start ?? schedule.day,
                        endDate: completion,
                        hasStartTime: start != nil,
                        hasEndTime: schedule.clock.end != nil,
                        classRoomName: examData.roomName,
                        classRoomBuildingName: examData.buildingName,
                        classRoomDistrict: examData.district,
                        description: examData.detail
                    )
                }
            )
        }
    }
}
