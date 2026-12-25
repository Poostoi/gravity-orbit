# Шаблон промпта

АРХИВ ранней realistic/colored-guide постановки. Не использовать для новых запусков
structural-flat. Актуальные точные промпты указаны в profile.json и копируются new-run.
Foreground-arm правила ниже исторические и не являются общими правилами анатомии.

```text
Asset: one isolated frame of a realistic 2D game walk-cycle sprite.

Input roles:
- CHARACTER_REFERENCE: identity, proportions, suit, backpack, materials and palette only.
- POSE_GUIDE: exact limb geometry and ground relation for this frame. Red is anatomical RIGHT; blue is anatomical LEFT.

Frame: {phase_id} of {phase_count} — {phase_name}.
Previous: {previous_summary}.
Current legs: {legs}.
Next: {next_summary}.
Arms: {arms}.
Body: {body}.

Visual arm-layer invariant when specified by the phase: name the anatomical side, require the foreground forearm and glove to visibly overlap the torso, and forbid the rear arm from crossing in front of it.

Priority: preserve limb identity and motion direction. Do not swap support and swing legs. Do not reinterpret the pose as a generic walking pose.

Style invariants: final canvas is exactly 384×512 pixels with a transparent background. Every phase uses the same camera orientation: the astronaut always faces screen-right in strict side profile. A left/right phase swap changes only anatomical limb roles, never the facing direction. Do not mirror, flip or turn the character left. Keep the same astronaut identity, helmet, suit, backpack, proportions, scale and ground anchor; realistic hand-painted game sprite; simplify micro-details when needed for pose accuracy; one complete character fully inside the canvas.

Reject conditions: {reject_conditions}.
Avoid text, watermark, extra limbs, cropped body, three-quarter view and unrequested objects.
```
