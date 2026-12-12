//
//  USTCExamDelegate.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/24.
//

import Foundation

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
        func parseDate(from: String) -> (startTime: Date, endTime: Date)? {
            let dateFormatter = DateFormatter()
            dateFormatter.calendar = ProductCalendar.calendar
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.timeZone = ProductCalendar.timeZone
            dateFormatter.dateFormat = "yyyy-MM-dd"

            guard let day = dateFormatter.date(from: String(from.prefix(10))) else { return nil }
            let parts = from.suffix(11).split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard parts.count == 4 else { return nil }
            let clock = ExamClock(start: parts[0] * 100 + parts[1], end: parts[2] * 100 + parts[3])
            guard let start = clock.startDate(on: day), let end = clock.endDate(on: day) else { return nil }
            return (start, end)
        }

        @LoginClient(.ustcAAS) var ustcAASClient: USTCAASClient

        if try await !_ustcAASClient.requireLogin() {
            throw BaseError.runtimeError("UstcUgAAS Not logined")
        }

        let exams = try await USTCAASService().fetchExams()
        for examData in exams {
            guard let parsed = parseDate(from: examData.dateTime) else {
                continue
            }

            let lessonCode = examData.lessonCode
            let courseName = examData.courseName
            let typeName = examData.examType

            try SwiftDataStack.modelContext.upsert(
                predicate: #Predicate<Exam> {
                    $0.lessonCode == lessonCode && $0.courseName == courseName && $0.typeName == typeName
                },
                update: { exam in
                    exam.startDate = parsed.startTime
                    exam.endDate = parsed.endTime
                    exam.hasStartTime = true
                    exam.hasEndTime = true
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
                        startDate: parsed.startTime,
                        endDate: parsed.endTime,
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
