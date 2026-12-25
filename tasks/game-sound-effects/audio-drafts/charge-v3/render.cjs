const fs = require('node:fs');
const path = require('node:path');
const { Params, SoundEffect } = require(process.argv[2]);

const p = new Params();
Object.assign(p, {
  wave_type: 1,
  p_env_attack: Math.sqrt(0.35 * 44100 / 100000),
  p_env_sustain: Math.sqrt(0.95 * 44100 / 100000),
  p_env_decay: Math.sqrt(0.20 * 44100 / 100000),
  p_env_punch: 0,
  p_base_freq: Math.sqrt(220 / 3528 - 0.001),
  p_freq_ramp: 0.07,
  p_lpf_freq: 0.29,
  p_lpf_ramp: 0.008,
  p_lpf_resonance: 0,
  sound_vol: 0.08,
  sample_rate: 44100,
  sample_size: 16,
});
const sound = new SoundEffect(p).generate();
if (sound.clipping) throw new Error('Clipped samples: ' + sound.clipping);
fs.writeFileSync(path.join(__dirname, 'charge_up_v3.wav'), Buffer.from(sound.dataURI.split(',')[1], 'base64'));
fs.writeFileSync(path.join(__dirname, 'settings.json'), JSON.stringify({
  params: p,
  permalink: 'https://sfxr.me/#' + p.toB58(),
  note: 'Permalink omits gain/sample format; use params for exact rendering. Pitch is provisional, not a verified track key.',
}, null, 2) + '\n');
console.log('Rendered charge_up_v3.wav, clipped samples: ' + sound.clipping);
