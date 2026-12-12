package mobile

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"testing/iotest"
)

type testNativeTransport func(*NativeRequest) *NativeResponse

func (f testNativeTransport) Send(request *NativeRequest) *NativeResponse {
	return f(request)
}

func TestNativeResponseOwnsItsBuffers(t *testing.T) {
	headers, body := []byte(`{"Content-Type":["application/json"]}`), []byte(`{"value":"retained"}`)
	response := NewNativeResponse(http.StatusOK, "https://server.example/path", headers, body)
	clear(headers)
	clear(body)
	gotHeaders, err := decodeNativeHeaders(response.Headers())
	if err != nil || gotHeaders.Get("Content-Type") != "application/json" {
		t.Fatalf("response headers %q, error %v", response.Headers(), err)
	}
	if got := string(response.Body()); got != `{"value":"retained"}` {
		t.Fatalf("response body %q", got)
	}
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

func TestNativeTransferRetainsBorrowedBytes(t *testing.T) {
	source := []byte{0, 1, 127, 128, 255}
	expected := bytes.Clone(source)
	var retained *NativeRequest
	call := NewNativeCall(testNativeTransport(func(request *NativeRequest) *NativeResponse {
		retained = request
		return NewNativeResponse(http.StatusOK, request.Target(), nil, request.Body())
	}))
	defer call.Cancel()
	response, err := NativeCallServerRequest(call, http.MethodPut, "https://server.example/object", nil, source)
	if err != nil {
		t.Fatal(err)
	}
	clear(source)
	if retained == nil || !bytes.Equal(retained.Body(), expected) {
		t.Fatal("request borrowed the caller's storage")
	}
	clear(retained.Body())
	if !bytes.Equal(response.Body(), expected) {
		t.Fatal("response borrowed the request's storage")
	}
}

type trackedBody struct {
	io.Reader
	closed int
}

func (b *trackedBody) Close() error { b.closed++; return nil }

type cancelAtEOF context.CancelFunc

func (cancel cancelAtEOF) Read([]byte) (int, error) {
	cancel()
	return 0, io.EOF
}

func TestNativeStreamingBodyCleanup(t *testing.T) {
	for _, tc := range []struct {
		name        string
		err         error
		cancelAtEOF bool
	}{
		{name: "success"},
		{name: "interrupted", err: io.ErrUnexpectedEOF},
		{name: "canceled", err: context.Canceled},
		{name: "canceled after read", err: context.Canceled, cancelAtEOF: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			body := &trackedBody{Reader: strings.NewReader("a=1&b=2")}
			if tc.cancelAtEOF {
				body.Reader = io.MultiReader(body.Reader, cancelAtEOF(cancel))
			} else if tc.err == context.Canceled {
				cancel()
			} else if tc.err != nil {
				body.Reader = io.MultiReader(body.Reader, iotest.ErrReader(tc.err))
			}
			request, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://server.example/form", body)
			if err != nil {
				t.Fatal(err)
			}
			transport := nativeRoundTripper{transport: testNativeTransport(func(req *NativeRequest) *NativeResponse {
				if tc.err != nil || string(req.Body()) != "a=1&b=2" {
					t.Fatalf("unexpected platform request %q", req.Body())
				}
				return NewNativeResponse(http.StatusOK, req.Target(), nil, nil)
			})}
			response, err := transport.RoundTrip(request)
			if response != nil {
				response.Body.Close()
			}
			if !errors.Is(err, tc.err) || body.closed != 1 || (response != nil) != (tc.err == nil) {
				t.Fatalf("error %v, closed %v", err, body.closed)
			}
		})
	}
}

func BenchmarkNativeServerTransfer(b *testing.B) {
	for _, sample := range []struct {
		name string
		size int
	}{
		{"1KiB", 1 << 10}, {"4MiB", 4 << 20},
	} {
		data := bytes.Repeat([]byte{0, 1, 128, 255}, sample.size/4)
		for _, method := range []string{http.MethodPut, http.MethodGet} {
			b.Run(method+"/"+sample.name, func(b *testing.B) {
				var send, receive []byte
				if method == http.MethodPut {
					send = data
				} else {
					receive = data
				}
				call := NewNativeCall(testNativeTransport(func(req *NativeRequest) *NativeResponse {
					if len(req.Body()) != len(send) {
						b.Fatal("request size")
					}
					return NewNativeResponse(http.StatusOK, req.Target(), nil, receive)
				}))
				defer call.Cancel()
				b.ReportAllocs()
				b.SetBytes(int64(len(data)))
				for b.Loop() {
					response, err := NativeCallServerRequest(call, method, "https://server.example/test", nil, send)
					if err != nil || response == nil || len(response.Body()) != len(receive) {
						b.Fatal("response size", err)
					}
				}
			})
		}
	}
}
