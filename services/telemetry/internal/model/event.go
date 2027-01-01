package model

import "encoding/json"

// BatchRequest описывает входящий батч событий от клиента.
type BatchRequest struct {
	Events []Event `json:"events"`
}

// Event описывает единое событие телеметрии Gravity Orbit.
type Event struct {
	SchemaVersion    int             `json:"schema_version"`
	Event            string          `json:"event"`
	TsMs             int64           `json:"ts_ms"`
	Seq              int             `json:"seq"`
	PlayerID         string          `json:"player_id"`
	SessionID        string          `json:"session_id"`
	PlatformID       string          `json:"platform_id"`
	PlatformUserHash string          `json:"platform_user_hash,omitempty"`
	Lang             string          `json:"lang,omitempty"`
	IsMobile         bool            `json:"is_mobile"`
	BuildVersion     string          `json:"build_version,omitempty"`
	ReceivedTsMs     int64           `json:"received_ts_ms,omitempty"`
	Payload          json.RawMessage `json:"payload"`
}

// LevelPayload отражает общие поля payload для уровневых и геймплейных событий.
type LevelPayload struct {
	LevelKey string `json:"level_key"`
}

// IngestResponse возвращается после успешного приёма батча.
type IngestResponse struct {
	Accepted int `json:"accepted"`
}

// LevelSummary содержит агрегированные счётчики по уровню.
type LevelSummary struct {
	LevelKey     string `json:"level_key"`
	Starts       int    `json:"starts"`
	Completes    int    `json:"completes"`
	Fails        int    `json:"fails"`
	Exits        int    `json:"exits"`
	LifeLost     int    `json:"life_lost"`
	StuckSignals int    `json:"stuck_signals"`
}

// SummaryResponse возвращается эндпоинтом /v1/summary.
type SummaryResponse struct {
	TotalEvents   int            `json:"total_events"`
	UniquePlayers int            `json:"unique_players"`
	UniqueSession int            `json:"unique_sessions"`
	Levels        []LevelSummary `json:"levels"`
}
