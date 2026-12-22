#!/usr/bin/env node
// ui-demo/ios-touch-demo/run-ios.cjs -- build the phone test app, put it on an iOS
// host, and read back the self-test tour's verdict.
//
//   node run-ios.cjs                 Simulator: build, install, capture console, screenshot
//   node run-ios.cjs --device        a paired iPhone: build, sign, install, capture console
//   node run-ios.cjs --standard      build WITHOUT <requestedDisplayResolution>high
//   node run-ios.cjs --build-only    build (and sign) only -- no host needed
//   node run-ios.cjs --timeout 60    seconds to wait for the tour's verdict (default 40)
//   node run-ios.cjs --keep          leave the app running after the capture
//   node run-ios.cjs --device --xcuitest   REAL fingers: XCUITest drives the app and
//                                          the app's own touch log is read back
//
// WHY THIS SCRIPT OWNS THE LAUNCH
// -------------------------------
// The compiler's `--target ios --ios-window` installs and launches, but a UIKit app
// never exits, so it launches DETACHED and says "its output is on the simulator
// screen" (src/ios.ts runOnSimulator / runOnDevice). The window arm has no text view
// either -- the log view belongs to the non-window host -- so the tour's trace() goes
// to the process's stdout, which nothing is attached to. This script therefore builds
// WITHOUT `--run` and does the install + attach itself:
//
//   Simulator   xcrun simctl launch --console-pty booted <bundleId>
//   device      xcrun devicectl device process launch --console --device <udid> <bundleId>
//
// Both attach stdout and would wait for an exit that never comes, so each is spawned
// and killed once the verdict line arrives (or the timeout expires).
//
// THE TWO COMPILER GAPS THIS SCRIPT USED TO WORK AROUND (BOTH FIXED)
// ------------------------------------------------------------------
// They lived in `applyIosWindowedArm` (as3compiler/src/ios.ts) and made ANY
// text-drawing iOS windowed build fail, so this demo could not be built without
// them. Both are fixed upstream (as3compiler cc2b3dc, 2026-12-22) and BOTH
// WORKAROUNDS ARE RETIRED HERE: this script now builds the plain `--air-app` +
// `--target ios --ios-window` shape and nothing else.
//
//   1. `cfg.sources` used to be REPLACED by three fixed files, which dropped the
//      `vendor/skia_text_glue.cc` that `--air-app` pushes in when the program uses
//      flash.text, while `ASC_HAVE_TEXT` stayed in the defines -- so the link died
//      on undefined `_sk_textlayout_*`. The arm now PRESERVES that source when the
//      defines ask for text. (The old workaround precompiled the file into
//      `libastextglue-asaotui-workaround.a` in the Skia output directory; that
//      archive is gone and nothing here recreates it.)
//
//   2. `cfg.defines` used to keep `ASC_HAVE_CURL=1` from `--air-app`'s networking
//      detection (the kit's ImageWidget builds a `URLRequest`), and there is no iOS
//      curl tree -- so the generated C asked for `<curl/curl.h>`. Both iOS arms now
//      drop the host-only curl defines themselves and print why, which puts
//      flash.net on its honest no-backend path (`as_job_run` reports
//      AS_JOB_ERR_UNSUPPORTED). (The old workaround was `--cflag -UASC_HAVE_CURL`.)
//
// If either ever regresses, the build fails loudly again rather than degrading
// quietly. Do not re-add a workaround here -- register it in compiler-gaps.md.

// WHAT "PASS" MEANS HERE
// ----------------------
// The tour injects touches through `Stage.dispatchTouch`, which pushes real
// SDL_TouchFingerEvents into SDL's queue (src/symbols.ts documents the hook). So a
// PASS means the whole path ran on this host: the glue's normalized->window
// conversion, the primary-finger latch, on_touch routing, the hit test, TouchEvent
// construction, and the kit's PointerRouter / TouchScrollable on top of it.
//
// It does NOT mean a human finger was involved: neither simctl nor devicectl can
// inject touches at the OS level (that needs XCUITest). See README.md, and
// `--xcuitest` below for the real-finger pass.

'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync, spawn } = require('child_process');

const here = __dirname;
const compilerDir = path.resolve(here, '..', '..', '..', 'as3compiler');
const appDir = here;
let descriptor = path.join(appDir, 'app.xml');
let outBase = path.join(appDir, 'build', 'IosTouchApp');

const argv = process.argv.slice(2);
const wantDevice = argv.includes('--device');
const buildOnly = argv.includes('--build-only');
const keepRunning = argv.includes('--keep');
const wantStandard = argv.includes('--standard');
const wantXcuitest = argv.includes('--xcuitest');

// `--standard` builds the SAME app with <requestedDisplayResolution>high</...> removed.
// G57 (the stage must be the SCREEN, not the descriptor) is a STANDARD-resolution
// symptom: a high frame is window-sized and fills the window anyway, so the regression
// can only be seen in this arm. The descriptor is written NEXT TO app.xml because
// --air-app resolves the app's src/ relative to it, and the output name differs so the
// two builds get different bundle ids and can sit on the same host.
if (wantStandard && fs.existsSync(descriptor)) {
  const xml = fs.readFileSync(descriptor, 'utf8');
  const stripped = xml.replace(/[ \t]*<requestedDisplayResolution>[^<]*<\/requestedDisplayResolution>\r?\n?/g, '');
  if (stripped === xml) {
    console.log('[ios] --standard: the descriptor has no <requestedDisplayResolution> to remove');
  }
  descriptor = path.join(appDir, 'app.standard.xml');
  fs.writeFileSync(descriptor, stripped);
  outBase = path.join(appDir, 'build', 'IosTouchAppStd');
  process.on('exit', () => { try { fs.unlinkSync(descriptor); } catch (e) { /* already gone */ } });
}
// Evidence pair per arm, so a standard run never overwrites the high one (and a device
// run never overwrites the simulator's).
const evidenceTag = (wantDevice ? 'ios-touch.device' : 'ios-touch') + (wantStandard ? '.standard' : '');
const timeoutSec = (() => {
  const i = argv.indexOf('--timeout');
  if (i >= 0 && argv[i + 1]) return Number(argv[i + 1]);
  return 40;
})();

if (!fs.existsSync(compilerDir)) {
  console.error('[ios] compiler tree not found at ' + compilerDir);
  process.exit(2);
}
if (!fs.existsSync(descriptor)) {
  console.error('[ios] descriptor not found: ' + descriptor);
  process.exit(2);
}

fs.mkdirSync(path.join(appDir, 'build'), { recursive: true });

// ---- 1. build -------------------------------------------------------------
//
// `--as-class-path kit` is what makes this an asaotui app rather than a bare AS3 one;
// `seam` is the kit's own bridge path the other demos pass too.
const args = [
  'src/index.ts',
  '--air-app', descriptor,
  '--main-class', 'iostouch.Main',
  '--target', 'ios',
  '--ios-window',
  '--cc', 'clang',
  '--as-class-path', path.resolve(here, '..', '..', 'seam'),
  '--as-class-path', path.resolve(here, '..', '..', 'kit'),
  '-o', outBase,
];
if (wantDevice) args.push('--ios-device');

console.log('[ios] building ' + (wantDevice ? 'DEVICE' : 'SIMULATOR') + ' arm ...');
const t0 = Date.now();
const build = spawnSync(process.execPath, args, {
  cwd: compilerDir, stdio: 'inherit', windowsHide: true,
  timeout: Number(process.env.ASC_BUILD_TIMEOUT_MS || 900000), killSignal: 'SIGKILL',
});
if (build.status !== 0) {
  console.error('[ios] BUILD FAILED (exit ' + build.status + ')');
  process.exit(1);
}
console.log('[ios] built in ' + ((Date.now() - t0) / 1000).toFixed(1) + 's');

const appPath = outBase + '.app';
if (!fs.existsSync(appPath)) {
  console.error('[ios] expected app bundle at ' + appPath);
  process.exit(1);
}

// The compiler derives the bundle id from the OUTPUT NAME, not from the descriptor's
// <id>: `com.example.` + the sanitized base name (src/ios.ts createIosApp). Reading it
// out of the built Info.plist keeps this script from re-deriving the rule and drifting.
function bundleIdOf(app) {
  const plist = fs.readFileSync(path.join(app, 'Info.plist'), 'utf8');
  const m = plist.match(/<key>CFBundleIdentifier<\/key>\s*<string>([^<]+)<\/string>/);
  return m ? m[1] : null;
}
const bundleId = bundleIdOf(appPath);
if (!bundleId) {
  console.error('[ios] could not read CFBundleIdentifier from ' + appPath);
  process.exit(1);
}
console.log('[ios] bundle id ' + bundleId);

if (buildOnly) {
  console.log('[ios] --build-only: stopping before the host');
  process.exit(0);
}

// ---- 2. install -----------------------------------------------------------
let launchCmd;
let launchArgs;
let deviceUdid = null;
let deviceHwUdid = null;
if (wantDevice) {
  const list = spawnSync('xcrun', ['devicectl', 'list', 'devices', '--json-output', '-'], { encoding: 'utf8' });
  if (list.status !== 0) {
    console.error('[ios] devicectl list failed: ' + (list.stderr || '').trim());
    process.exit(1);
  }
  let udid = null;
  let name = null;
  // devicectl takes the CORE DEVICE identifier; xcodebuild's -destination wants the
  // hardware UDID. They are different strings for the same phone.
  deviceHwUdid = null;
  try {
    const j = JSON.parse(list.stdout);
    const devs = (j.result && j.result.devices) || [];
    for (const d of devs) {
      const props = d.deviceProperties || {};
      const hw = d.hardwareProperties || {};
      if (props.developerModeStatus === 'enabled' && hw.platform === 'iOS') {
        udid = d.identifier; name = props.name; deviceHwUdid = hw.udid || null; break;
      }
    }
  } catch (e) { /* fall through to the error below */ }
  if (!udid) {
    console.error('[ios] no paired iOS device in developer mode (devicectl saw none)');
    process.exit(1);
  }
  console.log('[ios] device ' + name + ' (' + udid + ')');
  deviceUdid = udid;
  const inst = spawnSync('xcrun', ['devicectl', 'device', 'install', 'app', '--device', udid, appPath],
    { encoding: 'utf8' });
  if (inst.status !== 0) {
    console.error('[ios] devicectl install failed: ' + (inst.stderr || inst.stdout || '').trim());
    process.exit(1);
  }
  launchCmd = 'xcrun';
  launchArgs = ['devicectl', 'device', 'process', 'launch', '--console', '--device', udid, bundleId];
} else {
  const inst = spawnSync('xcrun', ['simctl', 'install', 'booted', appPath], { encoding: 'utf8' });
  if (inst.status !== 0) {
    console.error('[ios] simctl install failed: ' + (inst.stderr || inst.stdout || '').trim());
    process.exit(1);
  }
  // A previous run's app would keep the bundle id busy and swallow the new launch.
  spawnSync('xcrun', ['simctl', 'terminate', 'booted', bundleId], { encoding: 'utf8' });
  launchCmd = 'xcrun';
  launchArgs = ['simctl', 'launch', '--console-pty', 'booted', bundleId];
}

// ---- XCUITest: a REAL finger ----------------------------------------------
//
// Everything above proves the SDL touch path with SYNTHETIC events
// (Stage.dispatchTouch -> sk_touch_inject -> SDL_PushEvent). This is the only pass
// where a physical finger produces the UIKit touches, and XCUITest is the only way
// to get one from outside the app.
//
// The plan is built from the app's OWN aim points (written to its Documents once the
// layout has settled) rather than hardcoded here: this script would otherwise pin
// one device's layout, and the app already knows where its widgets are. The mode
// marker `xcuitest-mode.txt` switches the app into recorder mode (self-test tour
// off, every TouchEvent logged), and the log is read back out of the container --
// XCUITest's launch() detaches the console, so stdout is not an evidence channel.
function xcuitestFlow() {
  if (!wantDevice) {
    console.log('[xcuitest] NOTE: without --device this drives the SIMULATOR. It still goes '
      + 'through UIKit\'s real touch delivery (that is what XCUITest synthesizes), but it is '
      + 'not a human finger on real glass -- only the --device pass is that.');
  }
  if (wantDevice && !deviceHwUdid) {
    console.error('[xcuitest] devicectl did not report a hardware UDID for xcodebuild -destination');
    return 2;
  }
  const buildDir = path.join(appDir, 'build');
  // The app's container: devicectl on a device, `simctl get_app_container` on a
  // Simulator. Both paths are relative to the container root ("Documents/...").
  const simContainer = () => {
    const r = spawnSync('xcrun', ['simctl', 'get_app_container', 'booted', bundleId, 'data'], { encoding: 'utf8' });
    return r.status === 0 ? r.stdout.trim() : null;
  };
  const copyTo = (localFile, destRel) => {
    if (wantDevice) {
      return spawnSync('xcrun', ['devicectl', 'device', 'copy', 'to',
        '--device', deviceUdid, '--domain-type', 'appDataContainer', '--domain-identifier', bundleId,
        '--source', localFile, '--destination', destRel], { encoding: 'utf8' });
    }
    const c = simContainer();
    if (!c) return { status: 1, stderr: 'simctl get_app_container failed' };
    fs.mkdirSync(path.dirname(path.join(c, destRel)), { recursive: true });
    fs.copyFileSync(localFile, path.join(c, destRel));
    return { status: 0 };
  };
  const copyFrom = (srcRel, localFile) => {
    if (wantDevice) {
      return spawnSync('xcrun', ['devicectl', 'device', 'copy', 'from',
        '--device', deviceUdid, '--domain-type', 'appDataContainer', '--domain-identifier', bundleId,
        '--source', srcRel, '--destination', localFile], { encoding: 'utf8' });
    }
    const c = simContainer();
    if (!c || !fs.existsSync(path.join(c, srcRel))) {
      return { status: 1, stderr: 'no ' + srcRel + ' in the Simulator container' };
    }
    fs.copyFileSync(path.join(c, srcRel), localFile);
    return { status: 0 };
  };
  const launchApp = () => {
    if (wantDevice) {
      const r = spawnSync('xcrun', ['devicectl', 'device', 'process', 'launch',
        '--device', deviceUdid, '--json-output', '-', bundleId], { encoding: 'utf8' });
      let pid = null;
      try { pid = JSON.parse(r.stdout).result.process.processIdentifier; } catch (e) { /* optional */ }
      return { status: r.status, pid, text: ((r.stderr || '') + (r.stdout || '')).trim() };
    }
    const r = spawnSync('xcrun', ['simctl', 'launch', 'booted', bundleId], { encoding: 'utf8' });
    return { status: r.status, pid: null, text: ((r.stderr || '') + (r.stdout || '')).trim() };
  };
  const terminateApp = (pid) => {
    if (wantDevice) {
      if (pid == null) return;
      spawnSync('xcrun', ['devicectl', 'device', 'process', 'terminate', '--device', deviceUdid,
        '--pid', String(pid)], { encoding: 'utf8' });
    } else {
      spawnSync('xcrun', ['simctl', 'terminate', 'booted', bundleId], { encoding: 'utf8' });
    }
  };
  const tail = (r) => ((r.stderr || '') + (r.stdout || '')).trim().split('\n').slice(-3).join(' | ');
  // The mode marker is CONTENT (the app reads it), so "off" is a real state: a device
  // copy can overwrite a file but cannot delete one, and an interrupted run must
  // never leave the app stuck in recorder mode.
  const setMode = (text) => {
    const f = path.join(buildDir, 'xcuitest-mode.txt');
    fs.writeFileSync(f, text + '\n');
    return copyTo(f, 'Documents/xcuitest-mode.txt');
  };

  // 1. recorder mode on, then one launch by hand to collect the aim points.
  let r = setMode('manual');
  if (r.status !== 0) { console.error('[xcuitest] could not write the mode marker: ' + tail(r)); return 2; }

  const launched = launchApp();
  if (launched.status !== 0) {
    console.error('[xcuitest] launch failed: ' + launched.text);
    if (wantDevice) console.error('[xcuitest] (a locked device fails here -- unlock it and re-run)');
    setMode('off');
    return 2;
  }
  spawnSync('sleep', ['7']);

  const aimsFile = path.join(buildDir, 'xcuitest-aims.txt');
  try { fs.unlinkSync(aimsFile); } catch (e) { /* first run */ }
  r = copyFrom('Documents/xcuitest-aims.txt', aimsFile);
  terminateApp(launched.pid);
  if (r.status !== 0) { console.error('[xcuitest] could not read the aim points: ' + tail(r)); setMode('off'); return 2; }

  const aimsText = fs.readFileSync(aimsFile, 'utf8');
  fs.writeFileSync(path.join(appDir, evidenceTag + '.xcuitest.aims.txt'), aimsText);
  const aims = {};
  for (const line of aimsText.split('\n')) {
    const m = line.match(/^aim ([A-Za-z0-9_]+)=(.+)$/);
    if (m) aims[m[1]] = m[2].trim();
  }
  const used = ['btn', 'sw', 'dragFrom', 'dragTo', 'tab3', 'p2', 'tab2', 'cbA', 'rB', 'slVol'];
  const missing = used.filter((k) => !aims[k] || aims[k] === 'MISSING');
  if (missing.length) {
    console.error('[xcuitest] the app reported no aim point for: ' + missing.join(', '));
    console.error('[xcuitest] aims were:\n' + aimsText.trim());
    setMode('off');
    return 2;
  }
  // The steps are ORDERED: the drag aims at the Home page's scroller, so it only
  // means anything while Home is the active page.
  const plan = [
    'tap:' + aims.btn,
    'tap:' + aims.sw,
    'drag:' + aims.dragFrom + ',' + aims.dragTo,
    'tap:' + aims.tab3,
    'tap:' + aims.p2,
    'tap:' + aims.tab2,
    'tap:' + aims.cbA,
    'tap:' + aims.rB,
    'tap:' + aims.slVol,
    'twofinger',
  ];
  console.log('[xcuitest] plan ' + plan.join(';'));

  // 2. run the UI test. It must be xcodebuild's own launch(): a process started by
  // devicectl has no accessibility server for XCTest.
  // The entitlements sit NEXT TO the bundle, not inside it: the compiler writes them to
  // `join(app.appPath, '..', <bundleId>.entitlements)` (src/ios.ts signIosApp) and passes
  // that path to codesign.
  const entFile = path.join(path.dirname(appPath), bundleId + '.entitlements');
  const team = fs.existsSync(entFile)
    ? (fs.readFileSync(entFile, 'utf8')
        .match(/<key>com\.apple\.developer\.team-identifier<\/key>\s*<string>([^<]+)<\/string>/) || [])[1]
    : null;
  if (wantDevice && !team) {
    console.error('[xcuitest] no team id in ' + entFile + ' -- cannot sign the test runner');
    setMode('off');
    return 2;
  }
  let destination;
  if (wantDevice) {
    destination = 'id=' + deviceHwUdid;
  } else {
    let simUdid = null;
    const lst = spawnSync('xcrun', ['simctl', 'list', 'devices', 'booted', '-j'], { encoding: 'utf8' });
    try {
      const j = JSON.parse(lst.stdout);
      for (const list of Object.values(j.devices || {})) {
        for (const d of list) { if (d.state === 'Booted') { simUdid = d.udid; break; } }
        if (simUdid) break;
      }
    } catch (e) { /* fall through */ }
    if (!simUdid) { console.error('[xcuitest] no booted Simulator'); setMode('off'); return 2; }
    destination = 'platform=iOS Simulator,id=' + simUdid;
  }
  // The plan is COMPILED INTO the test bundle rather than passed through the
  // environment: xcodebuild does not hand the caller's environment to the UI-test
  // process (measured on the Simulator: a plan passed as IOS_TOUCH_PLAN arrived as
  // `steps=0` and the app's touch log stayed empty). Plan.swift is generated here and
  // restored to its committed default on exit, so a run never leaves the tree dirty.
  const planFile = path.join(appDir, 'uitest', 'iOSTouchUITests', 'Plan.swift');
  const planDefault = fs.readFileSync(planFile, 'utf8');
  process.on('exit', () => { try { fs.writeFileSync(planFile, planDefault); } catch (e) { /* best effort */ } });
  const swiftStr = (s) => '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
  fs.writeFileSync(planFile,
    '// GENERATED by `node run-ios.cjs --xcuitest` -- restored to the committed default\n'
    + '// when the run ends.\n'
    + 'enum TouchPlan {\n'
    + '    static let bundleId = ' + swiftStr(bundleId) + '\n'
    + '    static let settleMs = 6000\n'
    + '    static let steps: [String] = [\n'
    + plan.map((s) => '        ' + swiftStr(s) + ',').join('\n') + '\n'
    + '    ]\n'
    + '}\n');

  console.log('[xcuitest] xcodebuild test (destination ' + destination
    + (team ? ', team ' + team : '') + ') ...');
  const xcodeArgs = [
    'test',
    '-project', path.join(appDir, 'uitest', 'iOSTouchUITests.xcodeproj'),
    '-scheme', 'iOSTouchUITests',
    '-destination', destination,
    '-derivedDataPath', path.join(buildDir, 'uitest-dd'),
    '-only-testing:iOSTouchUITests/TouchTests/testRealTouches',
  ];
  if (team) xcodeArgs.push('DEVELOPMENT_TEAM=' + team);
  if (wantDevice) xcodeArgs.push('-allowProvisioningUpdates');
  const xt = spawnSync('xcodebuild', xcodeArgs, {
    encoding: 'utf8',
    timeout: Number(process.env.ASC_XCUITEST_TIMEOUT_MS || 900000),
    killSignal: 'SIGKILL',
    maxBuffer: 64 * 1024 * 1024,
  });
  const xtOut = (xt.stdout || '') + (xt.stderr || '');
  fs.writeFileSync(path.join(appDir, evidenceTag + '.xcuitest.xcodebuild.log'), xtOut);
  const xtOk = /\*\* TEST SUCCEEDED \*\*/.test(xtOut);
  const twoSkipped = /two-finger tap SKIPPED/.test(xtOut);
  if (!xtOk) {
    console.error('[xcuitest] xcodebuild did not report TEST SUCCEEDED (exit ' + xt.status + ')');
    console.error(xtOut.split('\n').slice(-25).join('\n'));
    setMode('off');
    return 2;
  }

  // 3. read the app's own touch log back and check it against what was sent.
  const logFile = path.join(buildDir, 'xcuitest-touch.log');
  try { fs.unlinkSync(logFile); } catch (e) { /* first run */ }
  r = copyFrom('Documents/xcuitest-touch.log', logFile);
  setMode('off');
  if (r.status !== 0) {
    console.error('[xcuitest] could not read the touch log: ' + tail(r));
    return 2;
  }
  const logText = fs.readFileSync(logFile, 'utf8');
  fs.writeFileSync(path.join(appDir, evidenceTag + '.xcuitest.touch.log'), logText);

  const events = [];
  for (const line of logText.split('\n')) {
    const m = line.match(/^(touch(?:Begin|Move|End)) id=(-?\d+) stage=([-\d.eE]+),([-\d.eE]+) local=[-\d.eE]+,[-\d.eE]+ primary=(\w+) \| (.*)$/);
    if (m) events.push({ type: m[1], id: Number(m[2]), x: Number(m[3]), y: Number(m[4]), primary: m[5], state: m[6] });
  }
  // One group per physical touch (begin -> moves -> end). Ids can interleave (two
  // fingers), so a group is keyed by its id and closed by its end.
  const groups = [];
  const open = new Map();
  for (const e of events) {
    if (e.type === 'touchBegin') {
      const g = { id: e.id, begin: e, events: [e], end: null };
      groups.push(g); open.set(e.id, g);
    } else {
      const g = open.get(e.id);
      if (g) { g.events.push(e); if (e.type === 'touchEnd') { g.end = e; open.delete(e.id); } }
    }
  }
  const parseState = (s) => {
    const o = {};
    for (const kv of (s || '').split(' ')) {
      const i = kv.indexOf('=');
      if (i > 0) o[kv.slice(0, i)] = kv.slice(i + 1);
    }
    return o;
  };
  const stateOf = (g) => parseState((g.end || g.begin).state);
  const num = (o, k) => Number(o[k]);
  const near = (a, b, tol) => Math.abs(a - b) <= tol;

  const checks = [];
  const fails = [];
  const check = (ok, msg) => { checks.push(msg); if (!ok) fails.push(msg); };

  const expected = 9 + (twoSkipped ? 0 : 2);
  check(groups.length === expected,
    'touch groups = ' + groups.length + ' (expected ' + expected + ': 8 taps + 1 drag'
      + (twoSkipped ? '' : ' + 2 fingers') + ')');

  const sent = plan.slice(0, 9);
  for (let i = 0; i < sent.length && i < groups.length; i++) {
    const step = sent[i];
    const pts = step.slice(step.indexOf(':') + 1).split(',').map(Number);
    const g = groups[i];
    check(near(g.begin.x, pts[0], 2) && near(g.begin.y, pts[1], 2),
      'step' + (i + 1) + ' ' + step.split(':')[0] + ' landed at ' + g.begin.x + ',' + g.begin.y
        + ' (sent ' + pts[0] + ',' + pts[1] + ')');
    check(g.end !== null, 'step' + (i + 1) + ' has a touchEnd');
  }

  // Effect checks: what the app DID with each finger.
  const s1 = groups[0] ? stateOf(groups[0]) : {};
  check(num(s1, 'clicks') >= 1, 'tap on the button incremented clicks (clicks=' + s1.clicks + ')');
  const s2 = groups[1] ? stateOf(groups[1]) : {};
  check(num(s2, 'toggles') >= 1, 'tap on the switch toggled it (toggles=' + s2.toggles + ')');
  const s3 = groups[2] ? stateOf(groups[2]) : {};
  const dragMoves = groups[2] ? groups[2].events.filter((e) => e.type === 'touchMove').length : 0;
  check(dragMoves >= 1, 'the drag produced touchMove events (' + dragMoves + ')');
  // Number(undefined) is NaN and `NaN !== 0` is TRUE, so this needs the finite guard
  // or a missing log line would read as a pass.
  check(Number.isFinite(Number(s3.svOffsetY)) && Number(s3.svOffsetY) !== 0,
    'the drag scrolled the scroller (svOffsetY=' + s3.svOffsetY + ')');
  const s4 = groups[3] ? stateOf(groups[3]) : {};
  check(num(s4, 'tab') === 3, 'tap on the Contacts tab switched pages (tab=' + s4.tab + ')');
  const s5 = groups[4] ? stateOf(groups[4]) : {};
  check(num(s5, 'row') === 2, 'tap on the third person selected row 2 (row=' + s5.row + ')');
  const s6 = groups[5] ? stateOf(groups[5]) : {};
  check(num(s6, 'tab') === 2, 'tap on the Controls tab switched pages (tab=' + s6.tab + ')');
  const s7 = groups[6] ? stateOf(groups[6]) : {};
  check(s7.cbA === 'true', 'tap on the checkbox checked it (cbA=' + s7.cbA + ')');
  const s8 = groups[7] ? stateOf(groups[7]) : {};
  check(s8.plan === 'y', 'tap on the Yearly radio selected it (plan=' + s8.plan + ')');
  const s9 = groups[8] ? stateOf(groups[8]) : {};
  check(near(num(s9, 'vol'), 0.75, 0.05), 'tap on the slider moved it to ~0.75 (vol=' + s9.vol + ')');

  if (!twoSkipped && groups.length >= 11) {
    const a = groups[9];
    const b = groups[10];
    check(a.id !== b.id, 'the two-finger tap arrived as two fingers (ids ' + a.id + ' and ' + b.id + ')');
    // The first finger down latches primary; the second must not also claim it.
    check((a.begin.primary === 'true') !== (b.begin.primary === 'true'),
      'exactly one of the two fingers is the primary (primary ' + a.begin.primary + '/' + b.begin.primary + ')');
  }

  for (const c of checks) console.log((fails.includes(c) ? '  FAIL ' : '  ok   ') + c);
  if (fails.length) {
    console.error('[xcuitest] FAIL ' + fails.length + ' of ' + checks.length + ' checks');
    return 1;
  }
  console.log('[xcuitest] PASS ' + checks.length + ' checks -- '
    + (wantDevice ? 'a real finger drove every gesture'
      : 'XCUITest touches drove every gesture (Simulator, not a human finger)'));
  return 0;
}

if (wantXcuitest) {
  process.exit(xcuitestFlow());
}

// ---- 3. launch, attached, and wait for the verdict ------------------------
let out = '';
let verdict = null;
let done = false;

const child = spawn(launchCmd, launchArgs, { stdio: ['ignore', 'pipe', 'pipe'] });
const onData = (buf) => {
  const s = buf.toString();
  out += s;
  process.stdout.write(s);
  const m = out.match(/iostouch: (PASS[^\n]*|FAIL[^\n]*)/);
  if (m && !verdict) {
    verdict = m[1];
    if (!keepRunning) finish();
  }
};
child.stdout.on('data', onData);
child.stderr.on('data', onData);

let finished = false;
function finish() {
  if (finished) return;
  finished = true;
  clearTimeout(timer);
  // SCREENSHOT FIRST, THEN KILL. Killing the attached `simctl launch --console-pty`
  // takes the app with it, and the screenshot then shows the home screen instead of
  // the app (measured: the first run's png was the launcher, with this app's icon on
  // it). A short settle first, so the app is on its final frame and the pty has
  // flushed.
  setTimeout(() => {
    // Each host writes its OWN pair, so a device run never overwrites the
    // simulator's evidence (and vice versa): ios-touch.png + ios-touch.console.txt
    // are the simulator's, ios-touch.device.png + ios-touch.device.console.txt the
    // device's.
    const shot = path.join(appDir, evidenceTag + '.png');
    const shotArgs = wantDevice
      ? ['devicectl', 'device', 'capture', 'screenshot', '--device', deviceUdid, '--destination', shot]
      : ['simctl', 'io', 'booted', 'screenshot', shot];
    const r = spawnSync('xcrun', shotArgs, { encoding: 'utf8' });
    if (r.status === 0) console.log('[ios] screenshot ' + shot);
    else console.error('[ios] screenshot failed: ' + (r.stderr || r.stdout || '').trim());
    if (!keepRunning) {
      try { child.kill('SIGTERM'); } catch (e) { /* already gone */ }
    }
    const consoleFile = path.join(appDir, evidenceTag + '.console.txt');
    fs.writeFileSync(consoleFile, out);
    if (!verdict) {
      console.error('[ios] NO VERDICT within ' + timeoutSec + 's (see ios-touch.console.txt)');
      process.exit(3);
    }
    console.log('[ios] verdict: ' + verdict);
    process.exit(verdict.startsWith('PASS') ? 0 : 1);
  }, 900);
}

const timer = setTimeout(() => { if (!done) finish(); }, timeoutSec * 1000);
child.on('exit', () => { done = true; if (!finished) finish(); });
