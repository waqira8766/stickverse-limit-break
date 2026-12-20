import { EventBus } from '../src/core/Events';
import { Battle } from '../src/combat/Battle';
import { ALL_FIGHTER_SPECS } from '../src/fighters/roster';
import { buildRosterFighter } from '../src/fighters/roster/Factory';
import { getUltimateScript } from '../src/abilities/Cinematics';
import { BTN, type InputFrame } from '../src/input/InputFrame';
const empty: InputFrame={held:0,pressed:0,dirX:0,dirY:0};
const press=(b:number):InputFrame=>({held:b,pressed:b,dirX:0,dirY:0});
let failures=0;
for (let i=0;i<ALL_FIGHTER_SPECS.length;i++) {
  const spec=ALL_FIGHTER_SPECS[i];
  const oppSpec=ALL_FIGHTER_SPECS[(i+1)%ALL_FIGHTER_SPECS.length];
  const def=buildRosterFighter(spec);
  const opp=buildRosterFighter(oppSpec);
  const script=getUltimateScript(def);
  for(const clip of Object.values(script.clips??{})) if(!def.clips.has(clip)) {console.log('MISSING CLIP',spec.id,clip);failures++;}
  const b=new Battle(new EventBus(),{seed:1000+i});
  b.startMatch(def,opp,{formLevels:[def.forms?.length??0,0]});
  for(let t=0;t<110;t++) b.update(empty,empty);
  try {
    for(let s=0;s<4;s++){
      b.setMeter(0,100);
      b.update(press([BTN.Special1,BTN.Special2,BTN.Special3,BTN.Special4][s]),empty);
      for(let t=0;t<70;t++) b.update(empty,empty);
    }
    b.setMeter(0,100);
    b.update(press(BTN.Transform),empty);
    for(let t=0;t<80;t++) b.update(empty,empty);
    if(!b.fighters[0].transformed) console.log('NO FORM',spec.id);
    b.setMeter(0,100);
    b.update(press(BTN.Ultimate),empty);
    for(let t=0;t<750 && b.cinematic;t++) b.update(empty,empty);
    console.log('OK',spec.id,'phase',b.phase,'hp',b.fighters[1].health,'form',b.fighters[0].form?.name??'base');
  } catch(e){ failures++; console.log('FAIL',spec.id,(e as Error).stack?.split('\n').slice(0,4).join(' | ')); }
}
console.log('failures',failures);
