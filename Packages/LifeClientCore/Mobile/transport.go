package mobile

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"

	"github.com/Life-USTC/client-core/server"
)

// NativeTransport performs I/O using the platform's session and cookie store.
type NativeTransport interface {
	Send(request *NativeRequest) *NativeResponse
}

type NativeRequest struct {
	method, target string
	headers, body  []byte
}

func (r *NativeRequest) Method() string  { return r.method }
func (r *NativeRequest) Target() string  { return r.target }
func (r *NativeRequest) Headers() []byte { return r.headers }
func (r *NativeRequest) Body() []byte    { return r.body }

type NativeResponse struct {
	status         int
	target         string
	headers, body  []byte
	failureMessage string
}

func NewNativeResponse(status int, target string, headers, body []byte) *NativeResponse {
	// Gomobile borrows NSData storage for the duration of the call. The
	// returned response lives longer than that storage.
	return &NativeResponse{status: status, target: target, headers: bytes.Clone(headers), body: bytes.Clone(body)}
}

func NewNativeFailure(message string) *NativeResponse {
	return &NativeResponse{failureMessage: message}
}

func (r *NativeResponse) Status() int     { return r.status }
func (r *NativeResponse) Target() string  { return r.target }
func (r *NativeResponse) Headers() []byte { return r.headers }
func (r *NativeResponse) Body() []byte    { return r.body }

// A nativeBody already owns the complete payload. Reading it back through
// io.ReadAll would allocate and grow another full-size buffer for every transfer.
type nativeBody struct{ *bytes.Buffer }

func (nativeBody) Close() error { return nil }

func bodyBytes(body io.Reader) ([]byte, error) {
	if body == nil {
		return nil, nil
	}
	if owned, ok := body.(nativeBody); ok {
		return owned.Next(owned.Len()), nil
	}
	return io.ReadAll(body)
}

type nativeRoundTripper struct{ transport NativeTransport }

func (t nativeRoundTripper) RoundTrip(request *http.Request) (*http.Response, error) {
	if request.Body != nil {
		defer request.Body.Close()
	}
	if err := request.Context().Err(); err != nil {
		return nil, err
	}
	body, err := bodyBytes(request.Body)
	if err != nil {
		return nil, err
	}
	headers, err := json.Marshal(request.Header)
	if err != nil {
		return nil, err
	}
	if err := request.Context().Err(); err != nil {
		return nil, err
	}

	res := t.transport.Send(&NativeRequest{
		method: request.Method, target: request.URL.String(),
		headers: headers, body: body,
	})
	if err := request.Context().Err(); err != nil {
		return nil, err
	}
	if res == nil || res.status == 0 && res.failureMessage == "" {
		return nil, errors.New("missing platform HTTP response")
	}
	if res.failureMessage != "" {
		return nil, errors.New(res.failureMessage)
	}

	finalURL, err := url.Parse(res.target)
	if err != nil {
		return nil, err
	}
	finalRequest := request.Clone(request.Context())
	finalRequest.URL = finalURL
	responseHeaders, err := decodeNativeHeaders(res.headers)
	if err != nil {
		return nil, err
	}
	return &http.Response{
		StatusCode:    res.status,
		Header:        responseHeaders,
		Body:          nativeBody{bytes.NewBuffer(res.body)},
		ContentLength: int64(len(res.body)),
		Request:       finalRequest,
	}, nil
}

type NativeCall struct {
	ctx    context.Context
	cancel context.CancelFunc
	http   *http.Client
}

func NewNativeCall(transport NativeTransport) *NativeCall {
	if transport == nil {
		return nil
	}
	ctx, cancel := context.WithCancel(context.Background())
	return &NativeCall{ctx: ctx, cancel: cancel, http: &http.Client{
		Transport: nativeRoundTripper{transport: transport},
		// The platform session handles redirects, including requests that
		// deliberately disallow redirects.
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}}
}

func (c *NativeCall) Cancel() { c.cancel() }

func NativeCallServerRequest(c *NativeCall, method, target string, headersJSON, body []byte) (*NativeResponse, error) {
	if err := c.ctx.Err(); err != nil {
		return nil, err
	}
	headers, err := decodeNativeHeaders(headersJSON)
	if err != nil {
		return nil, err
	}
	var reader io.Reader
	if len(body) != 0 {
		// NativeRequest may outlive the call that borrowed the platform's NSData.
		reader = nativeBody{bytes.NewBuffer(bytes.Clone(body))}
	}
	return readNativeResponse(server.Do(c.ctx, c.http, method, target, reader, headers))
}

func nativeCallServerOAuth(c *NativeCall, baseURL string, values url.Values) (*NativeResponse, error) {
	target, err := server.OAuthTokenEndpoint(baseURL)
	if err != nil {
		return nil, err
	}
	return readNativeResponse(server.PostOAuthForm(c.ctx, c.http, target, values, nil))
}

func readNativeResponse(response *http.Response, err error) (*NativeResponse, error) {
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	body, err := bodyBytes(response.Body)
	if err != nil {
		return nil, err
	}
	headers, err := json.Marshal(response.Header)
	if err != nil {
		return nil, err
	}
	return &NativeResponse{
		status: response.StatusCode, target: response.Request.URL.String(), headers: headers, body: body,
	}, nil
}

func decodeNativeHeaders(data []byte) (http.Header, error) {
	headers := http.Header{}
	if len(data) == 0 {
		return headers, nil
	}
	if err := json.Unmarshal(data, &headers); err != nil {
		return nil, err
	}
	return headers, nil
}

func ServerOAuthVerifier() (string, error) { return server.OAuthCodeVerifier() }

func ServerOAuthChallenge(verifier string) string { return server.OAuthCodeChallenge(verifier) }

func ServerOAuthAuthorize(baseURL, clientID, redirectURI, state, challenge, scope string) (string, error) {
	return server.OAuthAuthorizationURL(baseURL, clientID, redirectURI, state, challenge, scope)
}

func ServerOAuthCallback(callbackURL, redirectURI, expectedState string) (string, error) {
	return server.OAuthAuthorizationCode(callbackURL, redirectURI, expectedState)
}

type ServerOperation struct{ method, target string }

func (o *ServerOperation) Method() string { return o.method }
func (o *ServerOperation) Target() string { return o.target }

func BuildServerOperation(baseURL, operationID string, pathJSON, queryJSON []byte) (*ServerOperation, error) {
	path := map[string]string{}
	query := url.Values{}
	if err := json.Unmarshal(pathJSON, &path); err != nil {
		return nil, err
	}
	if err := json.Unmarshal(queryJSON, &query); err != nil {
		return nil, err
	}
	method, target, err := server.OperationTarget(baseURL, operationID, path, query)
	if err != nil {
		return nil, err
	}
	return &ServerOperation{method: method, target: target}, nil
}
