import { GOKU } from '../src/fighters/roster/universes/dragonball.goku';
import { buildRosterFighter } from '../src/fighters/roster/Factory';
const def = buildRosterFighter(GOKU);
console.log(def.id, def.name, def.moves.size, def.clips.size, def.specials, def.ultimate);
const normals = [...def.moves.values()].filter(m=>m.kind==='normal');
console.log('normals',normals.length, normals.map(m=>`${m.id}:${m.duration}:${m.animation}`).join('\n'));
const specials = [...def.moves.values()].filter(m=>m.kind==='special');
console.log('specials',specials.map(s=>`${s.id}:${s.ability}:${s.cost}`).join('\n'));
console.log('ultimate', def.moves.get(def.ultimate)?.duration);
