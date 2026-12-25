# Godot FMOD GDExtension (local vendor package)

Source: `utopia-rise/fmod-gdextension`, master commit `9c58e89bb83ca4ca215d5e86222f4293471313b5`.
Validated package archives: Linux SHA-256 `598d87bb6e35a4547624b5ea593a57dca7b66ad01c1421126a98d7583464dbd3`; Web SHA-256 `4ff035a6810c98bc97d09cee4640ce689787f97b84e562905369ece70513ded7`.

The addon is installed at `game/addons/fmod`. Its Linux and Web binaries are ignored by the nested vendor `.gitignore` and must be present locally; the Studio API 2.04.01 license is in `FMOD-LICENSE.TXT`.

The regular Godot ▶ run loads the Desktop banks from `artifacts/fmod/orbit/Build/Desktop` when a level starts. After building banks in Studio, restart the game process (F5) to load the new files. The event path is `event:/Orbit_Drift_Loop_2026`; `Level` restarts the 60-second event when FMOD reports it stopped because this Studio event has no loop region. Web export excludes the addon and retains the existing Godot audio streams.

The Studio event has a `charge_ratio` GameParameter (0–1) driving its Studio-authored volume and pitch curves. Godot updates it while the hero charges, holds the released value until physical takeoff, then resets it to 0; cancellation, landing, and respawn also reset it. Studio remains the only place that authors these curves. Flyby continues to use its existing Godot stream because this bank contains no Flyby event. FMOD Studio Live Update uses port 9264. The TCP listener was verified at `0.0.0.0:9264`; a Studio handshake was not. The installed addon exposes no loopback-only bind option. Keep the FMOD addon for local editor/debug runs, do not expose port 9264 through a firewall, and do not ship this native addon in public release builds. Save and build changes in Studio for them to persist into subsequent runs.
