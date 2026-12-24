//go:build !parity

package httpapi

import "net/http"

func traceGo(_, _ string, h http.HandlerFunc) http.HandlerFunc { return h }

func traceLegacy(h http.Handler) http.Handler { return h }
