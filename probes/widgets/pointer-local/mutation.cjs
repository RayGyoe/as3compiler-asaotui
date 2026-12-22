// probes/widgets/pointer-local/mutation.cjs -- proves probes/widgets/pointer-local CAN
// go red on the round that added `UiNode.localPointOf` (STATUS.md §3.3 #31).
//
// Every mutation is one CONTRACT, not one bug: each removes exactly the mechanism whose
// absence the probe is supposed to see, so a green run after a mutation would mean the
// probe is measuring nothing.
//
//   M1 the point is never lifted out of the TARGET's space   -> a tap on a row's label
//                                                              maps with the label's own
//                                                              y and the first row wins
//   M2 the point is built from stageX/stageY                 -> a router-built MouseEvent
//                                                              reports (0,0), so every
//                                                              touch clamps to 0
//   M3 the slider goes back to `e.stageX - n.absX`           -> both the press AND the
//                                                              drag read the stage point
//   M4 the list goes back to `e.localY`                      -> child-relative y against
//                                                              the container's rows
//   M5 the range slider goes back to `e.stageX - n.absX`     -> the low thumb snaps to 0
//   M6 ONLY the slider's DRAG path goes back                 -> the press stays right, so
//                                                              this is the half a
//                                                              press-only probe misses
//
// Each mutated file is restored in `finally` and its sha256 compared byte-for-byte with
// the pre-mutation hash: a mutation run can never leave the kit subtly altered.
//
// USAGE (from asaotui/):   node probes/widgets/pointer-local/mutation.cjs
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const DIR = __dirname;
const UI = path.resolve(DIR, '..', '..', '..');
const PROBE = 'probes/widgets/pointer-local';
const RESULTS = path.join(DIR, 'pointer-local-mutation.txt');

const sha = (p) => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');

const MUTATIONS = [
  {
    id: 'M1',
    file: 'kit/asaot/ui/UiNode.as',
    why: 'THE POINT IS NEVER LIFTED OUT OF THE TARGET: a tap on a row\'s label keeps the label\'s own y, '
      + 'which is inside the FIRST row\'s band, so the list selects row 0 whatever row was touched',
    find: '            return this.backing.globalToLocal(d.localToGlobal(p));',
    replace: '            return p;',
    expect: "a tap on row 1's LABEL selected row",
  },
  {
    id: 'M2',
    file: 'kit/asaot/ui/UiNode.as',
    why: 'THE POINT IS BUILT FROM stageX/stageY: a MouseEvent the router builds by hand has neither '
      + '(they are read-only and the constructor leaves them 0), so every touch lands on the origin',
    find: '            var p:Point = new Point(e.localX, e.localY);',
    replace: '            var p:Point = new Point(e.stageX, e.stageY);',
    expect: 'a touch at 75% of the track left the slider at',
  },
  {
    id: 'M3',
    file: 'kit/asaot/ui/kind/SliderWidget.as',
    why: 'THE SLIDER READS THE STAGE POINT AGAIN (both sites): the press and the drag clamp to 0',
    find: '            this.commit(n, this.valueAt(n, n.localPointOf(e).x));',
    replace: '            this.commit(n, this.valueAt(n, e.stageX - n.absX));',
    expect: 'a touch at 75% of the track left the slider at',
  },
  {
    id: 'M4',
    file: 'kit/asaot/ui/kind/ListWidget.as',
    why: 'THE LIST READS e.localY AGAIN: it is target-relative, so a tap on a row\'s label or badge maps '
      + 'into the first row and the selection never moves',
    find: '            var ly:Number = n.localPointOf(e).y;',
    replace: '            var ly:Number = e.localY;',
    expect: "a tap on row 1's LABEL selected row",
  },
  {
    id: 'M5',
    file: 'kit/asaot/ui/kind/RangeSliderWidget.as',
    why: 'THE RANGE SLIDER READS THE STAGE POINT AGAIN (both sites): a press at 10% snaps the low thumb to 0',
    find: '            var x:Number = n.localPointOf(e).x;',
    replace: '            var x:Number = e.stageX - n.absX;',
    expect: 'a touch at 10% left the low thumb at',
  },
  {
    id: 'M6',
    file: 'kit/asaot/ui/kind/SliderWidget.as',
    why: 'ONLY THE DRAG PATH GOES BACK: the press still lands at 25%, and the MOVE -- delivered on the '
      + 'node under the finger, not on the slider -- pulls the value to 0. A probe that only taps would '
      + 'stay green here',
    find: '            if (int(n.extra[DRAG]) == 0) return;\n            this.commit(n, this.valueAt(n, n.localPointOf(e).x));',
    replace: '            if (int(n.extra[DRAG]) == 0) return;\n            this.commit(n, this.valueAt(n, e.stageX - n.absX));',
    expect: 'a drag from 25% to 60% left the slider at',
  },
];

function runProbe() {
  return spawnSync(process.execPath, ['tools/probe.cjs', PROBE], { cwd: UI, encoding: 'utf8' });
}

const log = [];
const line = (s) => { console.log(s); log.push(s); };
let caught = 0;
let broken = 0;

const base = runProbe();
const baseOut = (base.stdout || '') + (base.stderr || '');
const baseVerdict = /RESULT: (PASS|FAIL)/.exec(baseOut);
line('baseline (unmutated): ' + (baseVerdict ? baseVerdict[0] : 'NO VERDICT -- build failure?'));

if (!baseVerdict || baseVerdict[1] !== 'PASS') {
  line('the baseline is not green; a mutation run would be meaningless. Aborting.');
  line('--- baseline output (tail) ---');
  for (const l of baseOut.split(/\r?\n/).slice(-25)) line('  ' + l);
  fs.writeFileSync(RESULTS, log.join('\n') + '\n');
  process.exit(1);
}
line('');

for (const m of MUTATIONS) {
  const file = path.join(UI, m.file);
  const before = fs.readFileSync(file, 'utf8');
  const beforeHash = sha(file);
  if (before.indexOf(m.find) < 0) {
    line(m.id + '  SKIPPED -- anchor text not found in ' + m.file
      + ' (the file drifted; fix the mutation, do not ignore it)');
    broken++;
    continue;
  }
  try {
    fs.writeFileSync(file, before.split(m.find).join(m.replace));
    const r = runProbe();
    const out = (r.stdout || '') + (r.stderr || '');
    const verdict = /RESULT: (PASS|FAIL)/.exec(out);
    const saidIt = out.indexOf(m.expect) >= 0;
    const buildFailed = /BUILD FAILED/.test(out);
    const timedOut = /TIMEOUT/.test(out);
    const ok = verdict != null && verdict[1] === 'FAIL' && saidIt && !buildFailed;
    if (ok) caught++; else broken++;
    line(m.id + '  ' + (ok ? 'CAUGHT' : 'MISSED (THIS IS BAD)') + '  ' + m.why);
    line('     verdict: ' + (verdict ? verdict[0] : 'none')
      + (buildFailed ? '  BUILD FAILED -- a mutation that does not compile proves nothing' : '')
      + (timedOut ? '  TIMEOUT -- the program never reached its verdict' : '')
      + (saidIt ? '' : '  MISSING the expected failure line "' + m.expect + '"'));
    const fails = out.split(/\r?\n/).filter((l) => /  FAIL  /.test(l));
    for (const f of fails.slice(0, 4)) line('     ' + f.trim());
    if (fails.length > 4) line('     ... and ' + (fails.length - 4) + ' more');
  } finally {
    fs.writeFileSync(file, before);
  }
  const afterHash = sha(file);
  line('     restore: ' + (afterHash === beforeHash
    ? 'byte-identical (' + afterHash.slice(0, 16) + ')'
    : 'MISMATCH ' + beforeHash.slice(0, 16) + ' -> ' + afterHash.slice(0, 16) + '  THIS IS BAD'));
  if (afterHash !== beforeHash) broken++;
}

line('');
line('MUTATION pointer-local: ' + caught + '/' + MUTATIONS.length + ' caught, ' + broken + ' problem(s)');
line(broken === 0 && caught === MUTATIONS.length ? 'RESULT: PASS' : 'RESULT: FAIL');
fs.writeFileSync(RESULTS, log.join('\n') + '\n');
process.exit(broken === 0 && caught === MUTATIONS.length ? 0 : 1);
