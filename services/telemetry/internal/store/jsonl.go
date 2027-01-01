package store

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"gravity-orbit-telemetry/internal/model"
)

// JSONLStore сохраняет события телеметрии в дневные JSONL-файлы.
type JSONLStore struct {
	dir string
	mu  sync.Mutex
}

// NewJSONLStore создаёт хранилище в указанной директории.
func NewJSONLStore(dir string) (*JSONLStore, error) {
	if strings.TrimSpace(dir) == "" {
		return nil, errors.New("data dir must not be empty")
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return nil, fmt.Errorf("create data dir: %w", err)
	}
	return &JSONLStore{dir: dir}, nil
}

// AppendBatch дописывает батч событий в файл за текущие UTC-сутки.
func (s *JSONLStore) AppendBatch(ctx context.Context, events []model.Event, receivedAt time.Time) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if len(events) == 0 {
		return nil
	}

	var buf bytes.Buffer
	receivedMs := receivedAt.UTC().UnixMilli()
	for _, evt := range events {
		evt.ReceivedTsMs = receivedMs
		if len(bytes.TrimSpace(evt.Payload)) == 0 {
			evt.Payload = json.RawMessage(`{}`)
		}
		line, err := json.Marshal(evt)
		if err != nil {
			return fmt.Errorf("marshal event: %w", err)
		}
		buf.Write(line)
		buf.WriteByte('\n')
	}

	filename := fmt.Sprintf("events-%s.jsonl", receivedAt.UTC().Format("2006-01-02"))
	path := filepath.Join(s.dir, filename)

	s.mu.Lock()
	defer s.mu.Unlock()

	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return fmt.Errorf("open jsonl file: %w", err)
	}
	defer f.Close()

	if _, err := f.Write(buf.Bytes()); err != nil {
		return fmt.Errorf("write jsonl batch: %w", err)
	}
	return nil
}

// LoadSummary агрегирует сводку по всем JSONL-файлам в директории.
func (s *JSONLStore) LoadSummary() (model.SummaryResponse, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	entries, err := os.ReadDir(s.dir)
	if err != nil {
		return model.SummaryResponse{}, fmt.Errorf("read data dir: %w", err)
	}

	players := make(map[string]struct{})
	sessions := make(map[string]struct{})
	levels := make(map[string]*model.LevelSummary)
	totalEvents := 0

	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".jsonl") {
			continue
		}
		path := filepath.Join(s.dir, entry.Name())
		if err := scanFileSummary(path, players, sessions, levels, &totalEvents); err != nil {
			return model.SummaryResponse{}, err
		}
	}

	levelList := make([]model.LevelSummary, 0, len(levels))
	for _, lvl := range levels {
		levelList = append(levelList, *lvl)
	}
	sort.Slice(levelList, func(i, j int) bool {
		return levelList[i].LevelKey < levelList[j].LevelKey
	})

	return model.SummaryResponse{
		TotalEvents:   totalEvents,
		UniquePlayers: len(players),
		UniqueSession: len(sessions),
		Levels:        levelList,
	}, nil
}

func scanFileSummary(
	path string,
	players map[string]struct{},
	sessions map[string]struct{},
	levels map[string]*model.LevelSummary,
	totalEvents *int,
) error {
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("open %s: %w", path, err)
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	scanner.Buffer(make([]byte, 0, 64*1024), 1024*1024)
	for scanner.Scan() {
		line := bytes.TrimSpace(scanner.Bytes())
		if len(line) == 0 {
			continue
		}
		var evt model.Event
		if err := json.Unmarshal(line, &evt); err != nil {
			continue
		}
		*totalEvents++
		if evt.PlayerID != "" {
			players[evt.PlayerID] = struct{}{}
		}
		if evt.SessionID != "" {
			sessions[evt.SessionID] = struct{}{}
		}

		var lp model.LevelPayload
		if len(evt.Payload) > 0 {
			_ = json.Unmarshal(evt.Payload, &lp)
		}
		if lp.LevelKey == "" {
			continue
		}
		lvl := levels[lp.LevelKey]
		if lvl == nil {
			lvl = &model.LevelSummary{LevelKey: lp.LevelKey}
			levels[lp.LevelKey] = lvl
		}
		switch evt.Event {
		case "level_start":
			lvl.Starts++
		case "level_complete":
			lvl.Completes++
		case "level_fail":
			lvl.Fails++
		case "level_exit":
			lvl.Exits++
		case "life_lost":
			lvl.LifeLost++
		case "stuck_signal":
			lvl.StuckSignals++
		}
	}
	return scanner.Err()
}
