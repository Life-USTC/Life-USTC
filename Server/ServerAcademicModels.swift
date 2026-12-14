//
//  ServerAcademicModels.swift
//  Life@USTC
//
//  Created on 2026/4/18.
//

import Foundation

// MARK: - Shared Named Entity

/// Reusable model for category, department, campus, title, etc.
struct NamedEntity: Codable, Identifiable, Hashable {
    let id: Int
    let nameCn: String
    let nameEn: String?
    let namePrimary: String?
    let nameSecondary: String?
}

// MARK: - Course

struct ServerCourseSummary: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let nameCn: String
    let nameEn: String?
    let category: NamedEntity?
    let classType: NamedEntity?
    let classify: NamedEntity?
    let educationLevel: NamedEntity?
    let gradation: NamedEntity?
    let type: NamedEntity?
}

struct ServerCourseDetail: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let nameCn: String
    let nameEn: String?
    let category: NamedEntity?
    let classType: NamedEntity?
    let classify: NamedEntity?
    let educationLevel: NamedEntity?
    let gradation: NamedEntity?
    let type: NamedEntity?
    let sections: [ServerCourseSectionRef]?
}

/// Section reference as embedded in course detail response.
struct ServerCourseSectionRef: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let credits: Double?
    let stdCount: Int?
    let limitCount: Int?
    let semester: ServerSemester?
    let campus: NamedEntity?
    let teachers: [ServerTeacherRef]?
}

// MARK: - Section

struct ServerSectionSummary: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let retiredAt: Date?
    let credits: Double?
    let period: Int?
    let stdCount: Int?
    let limitCount: Int?
    let course: ServerCourseSummary?
    let semester: ServerSemester?
    let campus: NamedEntity?
    let openDepartment: NamedEntity?
    let examMode: NamedEntity?
    let teachLanguage: NamedEntity?
    let teachers: [ServerTeacherRef]?
}

struct ServerSectionDetail: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let retiredAt: Date?
    let dateTimePlacePersonText: [String]?
    let credits: Double?
    let period: Int?
    let stdCount: Int?
    let limitCount: Int?
    let course: ServerCourseSummary?
    let semester: ServerSemester?
    let campus: NamedEntity?
    let openDepartment: NamedEntity?
    let examMode: NamedEntity?
    let teachLanguage: NamedEntity?
    let roomType: NamedEntity?
    let teachers: [ServerTeacherRef]?
    let schedules: [ServerScheduleEntry]?
    let scheduleGroups: [ServerScheduleGroup]?
    let exams: [ServerExamEntry]?
}

/// Decodes either numeric HHMM or a formatted time string.
enum ServerScheduleTime: Codable {
    case int(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            self = .int(intVal)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let v): try container.encode(v)
        case .string(let v): try container.encode(v)
        }
    }

    /// A malformed time must not turn into a published midnight.
    fileprivate var hhmm: Int? {
        switch self {
        case .int(let value):
            return value
        case .string(let value):
            return CampusTimeRange.hhmm(value[...])
        }
    }
}

private func firstPlaceLabel(_ labels: String?...) -> String? {
    for case let label? in labels {
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
    }
    return nil
}

struct ServerScheduleGroup: Codable, Identifiable {
    let id: Int
    let name: String?
}

// MARK: - Teacher

/// Minimal teacher reference embedded in sections/schedules.
struct ServerTeacherRef: Codable, Identifiable {
    let id: Int
    let nameCn: String
    let nameEn: String?
    let code: String?
}

struct ServerTeacherSummary: Codable, Identifiable {
    let id: Int
    let code: String?
    let nameCn: String
    let nameEn: String?
    let email: String?
    let department: NamedEntity?
    let teacherTitle: NamedEntity?
    // swiftlint:disable:next identifier_name
    let _count: TeacherSectionCount?

    struct TeacherSectionCount: Codable {
        let sections: Int
    }
}

struct ServerTeacherDetail: Codable, Identifiable {
    let id: Int
    let code: String?
    let nameCn: String
    let nameEn: String?
    let email: String?
    let telephone: String?
    let mobile: String?
    let address: String?
    let department: NamedEntity?
    let teacherTitle: NamedEntity?
    let sections: [ServerSectionSummary]?
    // swiftlint:disable:next identifier_name
    let _count: ServerTeacherSummary.TeacherSectionCount?
}

// MARK: - Schedule

/// Section details share the meeting fields with the public schedule.
/// Older details can omit the room. Teacher and section context is optional.
struct ServerScheduleEntry: Codable, Identifiable {
    let id: Int
    let periods: Double?
    let date: String?
    let weekday: Int
    let startTime: ServerScheduleTime
    let endTime: ServerScheduleTime
    let weekIndex: Int?
    let startUnit: Int?
    let endUnit: Int?
    let customPlace: String?
    let room: ServerRoom?
    let teachers: [ServerTeacherRef]?
    let section: ServerScheduleSectionRef?
    let scheduleGroup: ServerScheduleGroup?
    let teacherParticipations: [ServerScheduleTeacherParticipation]?

    var clock: CampusTimeRange { .init(start: startTime.hhmm, end: endTime.hhmm) }
    var location: String? { firstPlaceLabel(customPlace, room?.namePrimary, room?.name, room?.code) }
}

struct ServerScheduleTeacherParticipation: Codable, Identifiable {
    let teacher: ServerTeacherRef
    let periods: Double?
    let exerciseClass: Bool?

    var id: Int { teacher.id }
}

struct ServerRoom: Codable, Identifiable {
    let id: Int
    let name: String?
    let code: String?
    let namePrimary: String?
    let nameSecondary: String?
    let building: ServerBuilding?
    let roomType: NamedEntity?
}

struct ServerBuilding: Codable, Identifiable {
    let id: Int
    let name: String?
    let code: String?
    let namePrimary: String?
    let nameSecondary: String?
    let campus: NamedEntity?

    var displayName: String? { firstPlaceLabel(namePrimary, name, code) }
}

/// Section reference embedded in schedule entries.
struct ServerScheduleSectionRef: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let credits: Double?
    let course: ServerCourseSummary?
    let semester: ServerSemester?
}

// MARK: - Exam

struct ServerExamEntry: Codable, Identifiable {
    let id: Int
    let examDate: String?
    let startTime: Int?
    let endTime: Int?
    let examType: Int?
    let examMode: String?
    let examBatch: NamedEntity?
    let examRooms: [ServerExamRoom]?
}

struct ServerExamRoom: Codable, Identifiable {
    let id: Int
    let room: String?
    let count: Int?
}

extension [ServerExamRoom] {
    var roomSummary: String {
        compactMap { $0.room?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}
