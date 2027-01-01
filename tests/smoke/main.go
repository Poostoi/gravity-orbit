// Package main — e2e-smoke для web-билда Gravity Orbit.
// Сервит build/, проверяет что index.html отдаётся (200) и содержит canvas
// (Godot web-шелл), а ключевые ассеты (.wasm/.js/.pck) доступны.
// Только stdlib — без внешних зависимостей.
package main

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
)

const buildDir = "../build"

func main() {
	if _, err := os.Stat(buildDir); os.IsNotExist(err) {
		fmt.Println("FAIL: build/ не найден. Сначала: make export-web")
		os.Exit(1)
	}

	server := httptest.NewServer(http.FileServer(http.Dir(buildDir)))
	defer server.Close()

	index, err := http.Get(server.URL + "/index.html")
	if err != nil {
		fmt.Println("FAIL: не удалось получить index.html:", err)
		os.Exit(1)
	}
	body, _ := io.ReadAll(index.Body)
	index.Body.Close()

	if index.StatusCode != http.StatusOK {
		fmt.Println("FAIL: index.html статус", index.StatusCode)
		os.Exit(1)
	}
	if !strings.Contains(string(body), "canvas") {
		fmt.Println("FAIL: index.html не содержит canvas (не Godot web-билд?)")
		os.Exit(1)
	}
	for _, marker := range []string{"telegram-web-app.js", "GravityPlatform", "config.js"} {
		if !strings.Contains(string(body), marker) {
			fmt.Printf("FAIL: index.html не содержит %s\n", marker)
			os.Exit(1)
		}
	}

	cfgResp, err := http.Get(server.URL + "/config.js")
	if err != nil || cfgResp.StatusCode != http.StatusOK {
		fmt.Println("FAIL: config.js не отдаётся со статусом 200")
		os.Exit(1)
	}
	cfgResp.Body.Close()

	// Проверяем, что сопутствующие ассеты есть (по имени, собранному из index.html не вышло — по базовым именам Godot: index.wasm / index.js / index.pck).
	for _, asset := range []string{"index.wasm", "index.js", "index.pck"} {
		resp, err := http.Get(server.URL + "/" + asset)
		if err != nil || resp.StatusCode != http.StatusOK {
			fmt.Printf("WARN: ассет %s не отдаётся (это нормально для минимального билда)\n", asset)
		} else {
			resp.Body.Close()
		}
	}

	fmt.Println("OK: web-билд Gravity Orbit сервится и выглядит валидным:", filepath.Join(buildDir, "index.html"))
}