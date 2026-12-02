package mobile

import (
	"context"
	"errors"
	"net/http"
	"testing"
)

type testNativeTransport func(*NativeRequest) *NativeResponse

func (f testNativeTransport) Send(request *NativeRequest) *NativeResponse {
	return f(request)
}

func TestNativeTransportPreservesRequestAndLeavesRedirectsToPlatform(t *testing.T) {
	var requests int
	call := NewNativeCall(testNativeTransport(func(req *NativeRequest) *NativeResponse {
		requests++
		if req.Method() != http.MethodPut || req.Target() != "https://server.example/path" {
			t.Fatalf("request %s %s", req.Method(), req.Target())
		}
		headers, err := decodeNativeHeaders(req.Headers())
		if err != nil || headers.Get("Content-Type") != "application/octet-stream" {
			t.Fatalf("headers %s, err %v", req.Headers(), err)
		}
		if string(req.Body()) != "data" {
			t.Fatalf("body %q", req.Body())
		}
		return NewNativeResponse(http.StatusTemporaryRedirect, req.Target(),
			[]byte(`{"Location":["https://elsewhere.example/"]}`), nil)
	}))
	defer call.Cancel()

	response, err := NativeCallServerRequest(call, http.MethodPut, "https://server.example/path",
		[]byte(`{"Content-Type":["application/octet-stream"]}`), []byte("data"))
	if err != nil || response.Status() != http.StatusTemporaryRedirect || requests != 1 {
		t.Fatalf("response %+v, requests %d, err %v", response, requests, err)
	}
}

func TestNativeTransportPreservesPlatformFinalURL(t *testing.T) {
	call := NewNativeCall(testNativeTransport(func(req *NativeRequest) *NativeResponse {
		return NewNativeResponse(http.StatusOK, "https://jw.ustc.edu.cn/for-std/course-table/321", nil, nil)
	}))
	defer call.Cancel()
	student, err := NativeSchoolFetchStudentID(call.School())
	if err != nil || student != "321" {
		t.Fatalf("student %q, err %v", student, err)
	}
}

func TestNativeTransportHonorsCanceledCall(t *testing.T) {
	call := NewNativeCall(testNativeTransport(func(req *NativeRequest) *NativeResponse {
		t.Fatal("canceled request reached platform transport")
		return nil
	}))
	call.Cancel()
	_, err := NativeCallServerRequest(call, http.MethodGet, "https://server.example/path", nil, nil)
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("want cancellation, got %v", err)
	}
}
