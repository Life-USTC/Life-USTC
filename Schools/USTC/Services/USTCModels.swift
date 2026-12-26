//
//  USTCModels.swift
//  Life@USTC
//
//  Typed DTO models for USTC API responses.
//  Uses "DTO" suffix to avoid collision with SwiftData @Model types.
//

import Foundation

// MARK: - Catalog (catalog.ustc.edu.cn)

/// Semester from catalog.ustc.edu.cn/api/teach/semester/list
struct CatalogSemesterDTO: Codable {
    let id: Int
    let name: String?
    let nameEn: String?
    let startDate: String?
    let endDate: String?
    let yearCode: String?
    let termCode: Int?
}

/// Lesson from catalog.ustc.edu.cn/api/teach/lesson/list-for-teach/{semesterId}
struct CatalogLessonDTO: Codable {
    let id: Int
    let code: String?
    let courseCode: String?
    let courseName: String?
    let credits: Double?
    let teacherName: String?
    let deptName: String?
    let scheduleText: String?
}

/// Exam from catalog.ustc.edu.cn/api/teach/exam/list/{semesterId}
struct CatalogExamDTO: Codable {
    let id: Int?
    let lessonCode: String?
    let courseName: String?
    let examTime: String?
    let examPlace: String?
    let examType: String?
}
