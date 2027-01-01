package main

import (
	"context"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"gravity-orbit-telemetry/internal/httpapi"
	"gravity-orbit-telemetry/internal/store"
)

func main() {
	addr := flag.String("addr", envOrDefault("TELEMETRY_ADDR", ":8090"), "HTTP listen address")
	dataDir := flag.String("data-dir", envOrDefault("TELEMETRY_DATA_DIR", "./telemetry_data"), "JSONL data directory")
	apiKey := flag.String("api-key", os.Getenv("TELEMETRY_API_KEY"), "Optional X-API-Key")
	corsOrigin := flag.String("cors-origin", envOrDefault("TELEMETRY_CORS_ORIGIN", "*"), "CORS Allow-Origin header")
	flag.Parse()

	st, err := store.NewJSONLStore(*dataDir)
	if err != nil {
		log.Fatalf("init store: %v", err)
	}

	handler := httpapi.NewHandler(st, httpapi.Config{
		APIKey:     *apiKey,
		CORSOrigin: *corsOrigin,
	})

	srv := &http.Server{
		Addr:              *addr,
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      10 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	go func() {
		log.Printf("telemetry collector listening on %s (data=%s)", *addr, *dataDir)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("listen: %v", err)
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
}

func envOrDefault(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
