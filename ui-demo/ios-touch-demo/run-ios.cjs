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
if (wantDevice) {
  const list = spawnSync('xcrun', ['devicectl', 'list', 'devices', '--json-output', '-'], { encoding: 'utf8' });
  if (list.status !== 0) {
    console.error('[ios] devicectl list failed: ' + (list.stderr || '').trim());
    process.exit(1);
  }
  let udid = null;
  let name = null;
  try {
    const j = JSON.parse(list.stdout);
    const devs = (j.result && j.result.devices) || [];
    for (const d of devs) {
      const props = d.deviceProperties || {};
      const hw = d.hardwareProperties || {};
      if (props.developerModeStatus === 'enabled' && hw.platform === 'iOS') {
        udid = d.identifier; name = props.name; break;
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
