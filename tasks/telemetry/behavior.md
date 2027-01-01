# Поведение и жизненный цикл телеметрии

## Батчинг и сброс очереди
- События складываются в очередь в `Telemetry` (Autoload).
- Сброс (`flush`) выполняется:
  - по таймеру каждые `flush_interval_sec` (по умолчанию `5.0` с);
  - при достижении `max_batch_size` (по умолчанию `20` событий);
  - при завершении уровня (`level_complete`, `level_fail`, `level_exit`);
  - при скрытии вкладки / сворачивании (`visibility_changed(true)`) и закрытии окна (`NOTIFICATION_WM_CLOSE_REQUEST`) с `use_beacon = true`.
- Все сетевые и файловые операции работают строго в режиме *fire-and-forget*: сбой коллектора, блокировка CSP/AdBlock или отсутствие сети не влияют на геймплей.

## Детекторы залипания (`stuck_signal`)
- `wait_idle`: игрок находится в состоянии `GROUNDED` на одной планете `>= idle_stuck_threshold_sec` (`12.0` с). Срабатывает не более 1 раза за одну стоянку на планете.
- `weak_charge_loop`: подряд `>= repeat_stuck_threshold` (`3`) отмен слабого заряда (`charge_cancel`) без успешного отрыва.
- `same_planet_loop`: подряд `>= repeat_stuck_threshold` (`3`) приземлений на ту же самую планету (`to_planet == from_planet`).
- `checkpoint_deaths`: `>= repeat_stuck_threshold` (`3`) потерь жизней подряд без смены чекпоинта.
