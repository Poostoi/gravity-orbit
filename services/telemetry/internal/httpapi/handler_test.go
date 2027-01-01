package httpapi_test

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"gravity-orbit-telemetry/internal/httpapi"
	"gravity-orbit-telemetry/internal/model"
	"gravity-orbit-telemetry/internal/store"
)

func TestHandlerEventsAndAuth(t *testing.T) {
	st, err := store.NewJSONLStore(t.TempDir())
	if err != nil {
		t.Fatalf("NewJSONLStore: %v", err)
	}
	h := httpapi.NewHandler(st, httpapi.Config{
		APIKey:         "secret-key",
		CORSOrigin:     "https://example.com",
		MaxBatchEvents: 2,
	})

	// Preflight CORS
	req := httptest.NewRequest(http.MethodOptions, "/v1/events", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("expected 204 for OPTIONS, got %d", rec.Code)
	}
	if rec.Header().Get("Access-Control-Allow-Origin") != "https://example.com" {
		t.Fatalf("unexpected CORS header: %q", rec.Header().Get("Access-Control-Allow-Origin"))
	}

	// Healthcheck
	req = httptest.NewRequest(http.MethodGet, "/healthz", nil)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 for /healthz, got %d", rec.Code)
	}

	// Unauthorized
	body := []byte(`{"events":[{"event":"level_start","player_id":"p1","session_id":"s1"}]}`)
	req = httptest.NewRequest(http.MethodPost, "/v1/events", bytes.NewReader(body))
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 without API key, got %d", rec.Code)
	}

	// Valid batch
	req = httptest.NewRequest(http.MethodPost, "/v1/events", bytes.NewReader(body))
	req.Header.Set("X-API-Key", "secret-key")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusAccepted {
		t.Fatalf("expected 202 for valid batch, got %d (%s)", rec.Code, rec.Body.String())
	}

	// Summary
	req = httptest.NewRequest(http.MethodGet, "/v1/summary", nil)
	req.Header.Set("X-API-Key", "secret-key")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 for summary, got %d", rec.Code)
	}
	var summary model.SummaryResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &summary); err != nil {
		t.Fatalf("decode summary: %v", err)
	}
	if summary.TotalEvents != 1 {
		t.Fatalf("expected TotalEvents=1, got %d", summary.TotalEvents)
	}

	// Batch limit exceeded
	tooMany := []byte(`{"events":[
		{"event":"a","player_id":"p1","session_id":"s1"},
		{"event":"b","player_id":"p1","session_id":"s1"},
		{"event":"c","player_id":"p1","session_id":"s1"}
	]}`)
	req = httptest.NewRequest(http.MethodPost, "/v1/events", bytes.NewReader(tooMany))
	req.Header.Set("X-API-Key", "secret-key")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 when MaxBatchEvents exceeded, got %d", rec.Code)
	}

	// Invalid JSON -> 400
	req = httptest.NewRequest(http.MethodPost, "/v1/events", bytes.NewReader([]byte(`{broken`)))
	req.Header.Set("X-API-Key", "secret-key")
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid json, got %d", rec.Code)
	}

	// Method not allowed -> 405
	req = httptest.NewRequest(http.MethodGet, "/v1/events", nil)
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("expected 405 for GET /v1/events, got %d", rec.Code)
	}

	// MaxBodyBytes -> 413
	smallHandler := httpapi.NewHandler(st, httpapi.Config{
		APIKey:       "secret-key",
		MaxBodyBytes: 32,
	})
	req = httptest.NewRequest(http.MethodPost, "/v1/events", bytes.NewReader(body))
	req.Header.Set("X-API-Key", "secret-key")
	rec = httptest.NewRecorder()
	smallHandler.ServeHTTP(rec, req)
	if rec.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("expected 413 when MaxBodyBytes exceeded, got %d", rec.Code)
	}
}
