package middleware

import (
	"net/http"
	"strings"
)

// contentSecurityPolicy allows only same-origin code. Google Fonts is the
// one third-party origin (stylesheet + font files). Adding analytics or any
// other external script means adding its origin here.
var contentSecurityPolicy = strings.Join([]string{
	"default-src 'self'",
	"script-src 'self'",
	"style-src 'self' https://fonts.googleapis.com",
	"font-src https://fonts.gstatic.com",
	"img-src 'self' data:",
	"connect-src 'self'",
	"object-src 'none'",
	"base-uri 'self'",
	"form-action 'self'",
	"frame-ancestors 'none'",
}, "; ")

// SecureHeaders sets baseline security headers on every response.
//
// These provide defense-in-depth at the origin even when Cloudflare
// adds its own headers at the edge: if a request bypasses the CDN
// (e.g. direct IP access, internal health checks), these still apply.
//
//   - X-Content-Type-Options: prevents browsers from MIME-sniffing
//     a response away from its declared Content-Type.
//   - X-Frame-Options: blocks the site from being embedded in iframes
//     (clickjacking protection).
//   - Referrer-Policy: sends the full URL on same-origin requests but
//     only the origin on cross-origin requests.
//   - Permissions-Policy: disables browser APIs the site does not use,
//     reducing the attack surface of any future XSS.
//   - Content-Security-Policy: limits where scripts, styles, fonts and
//     images may load from, so injected markup cannot pull in code.
func SecureHeaders(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Referrer-Policy", "strict-origin-when-cross-origin")
		w.Header().Set("Permissions-Policy", "camera=(), microphone=(), geolocation=()")
		w.Header().Set("Content-Security-Policy", contentSecurityPolicy)

		next.ServeHTTP(w, r)
	})
}
