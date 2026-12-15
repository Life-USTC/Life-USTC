package mobile

import (
	"errors"

	"github.com/Life-USTC/client-core/server"
)

func NativeCallServerOAuthCode(c *NativeCall, baseURL, clientID, redirectURI, code, verifier string) (*NativeResponse, error) {
	return nativeCallServerOAuth(c, baseURL, server.OAuthAuthorizationCodeForm(clientID, redirectURI, code, verifier))
}

func NativeCallServerOAuthRefresh(c *NativeCall, baseURL, clientID, refreshToken string) (*NativeResponse, error) {
	return nativeCallServerOAuth(c, baseURL, server.OAuthRefreshForm(clientID, refreshToken, "", nil))
}

func ServerBearerAuthorization(accessToken string) string {
	return server.BearerAuthorization(accessToken)
}

type NativeAuthorizationRetry struct{ plan server.AuthorizationRetry }

func (p *NativeAuthorizationRetry) Retry() bool   { return p.plan.Retry }
func (p *NativeAuthorizationRetry) Refresh() bool { return p.plan.Refresh }

func ServerAuthorizationRetry(status int, canRetry, hasRefreshToken, tokenUnchanged bool) *NativeAuthorizationRetry {
	return &NativeAuthorizationRetry{
		plan: server.PlanAuthorizationRetry(status, canRetry, hasRefreshToken, tokenUnchanged),
	}
}

func ServerOAuthGrantRejected(status int, body []byte) bool {
	return server.OAuthGrantRejected(status, body)
}

func ServerAttachmentAllowed(baseURL, targetURL, method string) bool {
	return server.AttachmentRequestAllowed(baseURL, targetURL, method)
}

type NativeUploadTarget struct {
	value             string
	invalidAttachment bool
}

func (t *NativeUploadTarget) Value() string                 { return t.value }
func (t *NativeUploadTarget) InvalidAttachmentTarget() bool { return t.invalidAttachment }

func ServerUploadTarget(baseURL, raw, key string, size, maxSize, quota, used int64) (*NativeUploadTarget, error) {
	target, err := server.UploadReservationTarget(baseURL, raw, key, size, maxSize, quota, used)
	if errors.Is(err, server.ErrInvalidAttachmentTarget) {
		return &NativeUploadTarget{invalidAttachment: true}, nil
	}
	if err != nil {
		return nil, err
	}
	return &NativeUploadTarget{value: target}, nil
}
