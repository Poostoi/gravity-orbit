package store_test

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"gravity-orbit-telemetry/internal/model"
	"gravity-orbit-telemetry/internal/store"
)

func TestJSONLStoreAppendAndSummary(t *testing.T) {
	dir := t.TempDir()
	st, err := store.NewJSONLStore(dir)
	if err != nil {
		t.Fatalf("NewJSONLStore: %v", err)
	}

	events := []model.Event{
		{
			SchemaVersion: 1,
			Event:         "level_start",
			TsMs:          1000,
			Seq:           1,
			PlayerID:      "p1",
			SessionID:     "s1",
			PlatformID:    "telegram",
			Payload:       json.RawMessage(`{"level_key":"L01"}`),
		},
		{
			SchemaVersion: 1,
			Event:         "life_lost",
			TsMs:          2000,
			Seq:           2,
			PlayerID:      "p1",
			SessionID:     "s1",
			PlatformID:    "telegram",
			Payload:       json.RawMessage(`{"level_key":"L01","reason":"void_flight"}`),
		},
		{
			SchemaVersion: 1,
			Event:         "level_complete",
			TsMs:          3000,
			Seq:           3,
			PlayerID:      "p1",
			SessionID:     "s1",
			PlatformID:    "telegram",
			Payload:       json.RawMessage(`{"level_key":"L01"}`),
		},
	}

	if err := st.AppendBatch(context.Background(), events, time.Date(2026, 12, 28, 10, 0, 0, 0, time.UTC)); err != nil {
		t.Fatalf("AppendBatch: %v", err)
	}

	summary, err := st.LoadSummary()
	if err != nil {
		t.Fatalf("LoadSummary: %v", err)
	}
	if summary.TotalEvents != 3 || summary.UniquePlayers != 1 || summary.UniqueSession != 1 {
		t.Fatalf("unexpected totals: %+v", summary)
	}
	if len(summary.Levels) != 1 || summary.Levels[0].Starts != 1 || summary.Levels[0].Completes != 1 || summary.Levels[0].LifeLost != 1 {
		t.Fatalf("unexpected level summary: %+v", summary.Levels)
	}
}
