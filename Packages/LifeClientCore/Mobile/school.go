package mobile

import "github.com/Life-USTC/client-core/school"

func (c *NativeCall) School() *NativeSchool {
	return &NativeSchool{call: c, client: school.NewNativeClient(c.http)}
}

type NativeSchool struct {
	call   *NativeCall
	client *school.NativeClient
}

type NativeSessionResult struct{ established bool }

func (r *NativeSessionResult) Established() bool { return r.established }

func NativeSchoolEstablishAASSession(s *NativeSchool) (*NativeSessionResult, error) {
	established, err := s.client.EstablishAASSession(s.call.ctx)
	if err != nil {
		return nil, err
	}
	return &NativeSessionResult{established: established}, nil
}

func NativeSchoolFetchStudentID(s *NativeSchool) (string, error) {
	return s.client.FetchStudentID(s.call.ctx)
}

func NativeSchoolFetchCourseTable(s *NativeSchool, semesterID int64, studentID string) ([]byte, error) {
	return s.client.FetchCourseTable(s.call.ctx, int(semesterID), studentID)
}

func NativeSchoolFetchExamTable(s *NativeSchool) ([]byte, error) {
	return s.client.FetchExamTable(s.call.ctx)
}

func NativeSchoolFetchScoreList(s *NativeSchool, trainTypeID int64) ([]byte, error) {
	return s.client.FetchScoreList(s.call.ctx, int(trainTypeID))
}

func NativeSchoolFetchScheduleTable(s *NativeSchool, semesterID, studentID string) ([]byte, error) {
	return s.client.FetchScheduleTable(s.call.ctx, semesterID, studentID)
}

func NativeSchoolEstablishBlackboardSession(s *NativeSchool) (*NativeSessionResult, error) {
	established, err := s.client.EstablishBlackboardSession(s.call.ctx)
	if err != nil {
		return nil, err
	}
	return &NativeSessionResult{established: established}, nil
}

func NativeSchoolFetchBlackboardEvents(s *NativeSchool) ([]byte, error) {
	return s.client.FetchBlackboardEvents(s.call.ctx)
}

func NativeSchoolEstablishGraduateAppSession(s *NativeSchool) error {
	return s.client.EstablishGraduateAppSession(s.call.ctx)
}

func NativeSchoolFetchGraduateAppCourses(s *NativeSchool) ([]byte, error) {
	return s.client.FetchGraduateAppCourses(s.call.ctx)
}

func NativeSchoolFetchStaticSemesters(s *NativeSchool, baseURL string) ([]byte, error) {
	return s.client.FetchStaticSemesters(s.call.ctx, baseURL)
}

func NativeSchoolFetchStaticBus(s *NativeSchool, baseURL string) ([]byte, error) {
	return s.client.FetchStaticBus(s.call.ctx, baseURL)
}

func NativeSchoolFetchStaticCourseList(s *NativeSchool, baseURL, semesterID string) ([]byte, error) {
	return s.client.FetchStaticCourseList(s.call.ctx, baseURL, semesterID)
}

func NativeSchoolFetchStaticCourse(s *NativeSchool, baseURL, semesterID string, courseID int64) ([]byte, error) {
	return s.client.FetchStaticCourse(s.call.ctx, baseURL, semesterID, int(courseID))
}

func NativeSchoolFetchGraduateCourseIDs(s *NativeSchool, baseURL, semesterID string) (*USTCLessonIDs, error) {
	ids, err := s.client.FetchGraduateCourseIDs(s.call.ctx, baseURL, semesterID)
	if err != nil {
		return nil, err
	}
	return &USTCLessonIDs{values: ids}, nil
}

func NativeSchoolFetchCatalogSemesters(s *NativeSchool, baseURL string) ([]byte, error) {
	return s.client.FetchCatalogSemesters(s.call.ctx, baseURL)
}

func NativeSchoolFetchCatalogLessons(s *NativeSchool, baseURL string, semesterID int64) ([]byte, error) {
	return s.client.FetchCatalogLessons(s.call.ctx, baseURL, int(semesterID))
}

func NativeSchoolFetchCatalogExams(s *NativeSchool, baseURL string, semesterID int64) ([]byte, error) {
	return s.client.FetchCatalogExams(s.call.ctx, baseURL, int(semesterID))
}
