package httpapi

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"gravity-orbit-telemetry/internal/model"
)

// Store определяет интерфейс хранилища событий.
type Store interface {
	AppendBatch(ctx context.Context, events []model.Event, receivedAt time.Time) error
	LoadSummary() (model.SummaryResponse, error)
}

// Config задаёт параметры HTTP-обработчика коллектора.
type Config struct {
	APIKey         string
	CORSOrigin     string
	MaxBodyBytes   int64
	MaxBatchEvents int
}

// Handler обрабатывает HTTP-запросы приёма и сводки телеметрии.
type Handler struct {
	store Store
	cfg   Config
	mux   *http.ServeMux
}

// NewHandler создаёт настроенный HTTP-обработчик.
func NewHandler(store Store, cfg Config) *Handler {
	if cfg.CORSOrigin == "" {
		cfg.CORSOrigin = "*"
	}
	if cfg.MaxBodyBytes <= 0 {
		cfg.MaxBodyBytes = 262144
	}
	if cfg.MaxBatchEvents <= 0 {
		cfg.MaxBatchEvents = 200
	}

	h := &Handler{
		store: store,
		cfg:   cfg,
		mux:   http.NewServeMux(),
	}
	h.mux.HandleFunc("/healthz", h.handleHealth)
	h.mux.HandleFunc("/v1/events", h.handleEvents)
	h.mux.HandleFunc("/v1/summary", h.handleSummary)
	return h
}

func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Access-Control-Allow-Origin", h.cfg.CORSOrigin)
	w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
	w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-API-Key")
	if r.Method == http.MethodOptions {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	h.mux.ServeHTTP(w, r)
}

func (h *Handler) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	writeJSON(w, http.StatusOK, struct {
		Status string `json:"status"`
	}{Status: "ok"})
}

func (h *Handler) handleEvents(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !h.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}

	r.Body = http.MaxBytesReader(w, r.Body, h.cfg.MaxBodyBytes)
	var req model.BatchRequest
	dec := json.NewDecoder(r.Body)
	if err := dec.Decode(&req); err != nil {
		var maxErr *http.MaxBytesError
		if errors.As(err, &maxErr) {
			http.Error(w, "payload too large", http.StatusRequestEntityTooLarge)
			return
		}
		http.Error(w, "invalid json", http.StatusBadRequest)
		return
	}

	if len(req.Events) == 0 || len(req.Events) > h.cfg.MaxBatchEvents {
		http.Error(w, "invalid events count", http.StatusBadRequest)
		return
	}
	for _, evt := range req.Events {
		if strings.TrimSpace(evt.Event) == "" ||
			strings.TrimSpace(evt.PlayerID) == "" ||
			strings.TrimSpace(evt.SessionID) == "" {
			http.Error(w, "event, player_id and session_id are required", http.StatusBadRequest)
			return
		}
	}

	if err := h.store.AppendBatch(r.Context(), req.Events, time.Now().UTC()); err != nil {
		http.Error(w, "storage error", http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusAccepted, model.IngestResponse{Accepted: len(req.Events)})
}

func (h *Handler) handleSummary(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !h.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	summary, err := h.store.LoadSummary()
	if err != nil {
		http.Error(w, "summary error", http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusOK, summary)
}

func (h *Handler) authorized(r *http.Request) bool {
	if h.cfg.APIKey == "" {
		return true
	}
	got := r.Header.Get("X-API-Key")
	return subtle.ConstantTimeCompare([]byte(got), []byte(h.cfg.APIKey)) == 1
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
