# Evaluation

- P0: pending user review
- P1: fail
- P2: pending user review
- P3: pending user review

## Notes

P1 fails. Although the guide draws the left arm over the torso in phases 3–7, the generated astronaut keeps the left arm permanently hidden under the backpack while the right arm stays in front. The character reference establishes a stronger prior that the left arm is a far-side, occluded limb. A colored stick guide and text do not reliably override that occlusion relationship. Future work must use deterministic layered compositing or a full visual reference whose left forearm is already visible across the torso; do not retry the same whole-sheet prompt with more arm wording. No cells are accepted or extracted.
