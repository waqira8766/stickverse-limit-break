import { ALL_FIGHTER_SPECS } from '../src/fighters/roster';
for (const s of ALL_FIGHTER_SPECS) {
  if (s.stats.maxHealth > 1150 || s.stats.maxHealth < 850) console.log('HP',s.id,s.stats.maxHealth);
  for (const f of s.forms) {
    if (f.defenseMultiplier < 1) console.log('DEF',s.id,f.name,f.defenseMultiplier);
    if (f.speedMultiplier < 1) console.log('SPD',s.id,f.name,f.speedMultiplier);
  }
}
