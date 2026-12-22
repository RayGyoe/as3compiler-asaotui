#!/usr/bin/env node
// ui-demo/ios-touch-demo/run-ios.cjs -- build the phone test app, put it on an iOS
// host, and read back the self-test tour's verdict.
//
//   node run-ios.cjs                 Simulator: build, install, capture console, screenshot
//   node run-ios.cjs --device        a paired iPhone: build, sign, install, capture console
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
// THE TWO COMPILER GAPS THIS SCRIPT WORKS AROUND
// ----------------------------------------------
// Both live in `applyIosWindowedArm` (as3compiler/src/ios.ts) and both make ANY
// text-drawing iOS windowed build fail, so this demo cannot be built without them.
// They are registered in asaotui/compiler-gaps.md; this script exists so the touch
// path can be verified while they are open, not to hide them.
//
//   1. `cfg.sources` is REPLACED by three fixed files, which drops the
//      `vendor/skia_text_glue.cc` that `--air-app` had pushed in (src/index.ts
//      pushes it when the program uses flash.text, and adds `ASC_HAVE_TEXT` to the
//      defines). The generated C then references `_sk_textlayout_*` and the link
//      dies on undefined symbols. WORKAROUND: precompile that one file with the
//      same triple/defines and drop it into the Skia output directory as
//      `libastextglue-asaotui-workaround.a` -- `applyIosWindowedArm` links every
//      `.a` it finds there, and the name sorts before `libskparagraph.a`, which is
//      the order a static library needs.
//
//   2. `cfg.defines` is NOT sanitized, so `ASC_HAVE_CURL=1` survives from
//      `--air-app`'s networking detection (the kit's ImageWidget builds a
//      `URLRequest`). There is no iOS curl tree -- `vendor/curl/lib` has macOS and
//      Windows only, and the iOS SDK ships no libcurl -- so the generated C asks for
//      `<curl/curl.h>` and then for `curl_*` symbols. WORKAROUND: `--cflag
//      -UASC_HAVE_CURL`. `cfg.cFlags` lands AFTER the defines on every COMPILE step,
//      and the generated C wraps the whole curl backend in `#if defined(ASC_HAVE_CURL)`,
//      so the undefine makes it take the honest no-backend path (`as_job_run`
//      reports AS_JOB_ERR_UNSUPPORTED). The link step carries no cFlags, which is
//      exactly why this has to be an undefine rather than a `-L`/`-l`.
//
// Delete the workaround archive once the compiler fixes gap 1: the name is unique
// on purpose, so `rm` on it cannot remove a real Skia archive.
//
// WHAT "PASS" MEANS HERE
// ----------------------
// The tour injects touches through `Stage.dispatchTouch`, which pushes real
// SDL_TouchFingerEvents into SDL's queue (src/symbols.ts documents the hook). So a
// PASS means the whole path ran on this host: the glue's normalized->window
// conversion, the primary-finger latch, on_touch routing, the hit test, TouchEvent
// construction, and the kit's PointerRouter / TouchScrollable on top of it.
//
// It does NOT mean a human finger was involved: neither simctl nor devicectl can
// inject touches at the OS level (that needs XCUITest). See README.md.

'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync, spawn } = require('child_process');

const here = __dirname;
const compilerDir = path.resolve(here, '..', '..', '..', 'as3compiler');
const appDir = here;
const descriptor = path.join(appDir, 'app.xml');
const outBase = path.join(appDir, 'build', 'IosTouchApp');

const argv = process.argv.slice(2);
const wantDevice = argv.includes('--device');
const buildOnly = argv.includes('--build-only');
const keepRunning = argv.includes('--keep');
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

// ---- 0. workaround for compiler gap 1: the text glue ------------------------
//
// Skia output dir for the arm being built. `applyIosWindowedArm` links every `.a`
// it finds here, which is what makes this workaround possible at all.
const btDir = path.resolve(compilerDir, '..', 'build-tools');
const skiaOut = path.join(btDir, 'skia-src', 'out', wantDevice ? 'ios-arm64' : 'ios-arm64-sim');
const sdlDir = path.join(btDir, wantDevice ? 'sdl2-ios-device-build' : 'sdl2-ios-sim-build');
const glueArchive = path.join(skiaOut, 'libastextglue-asaotui-workaround.a');

if (!fs.existsSync(glueArchive)) {
  const sdkPath = spawnSync('xcrun', ['--sdk', wantDevice ? 'iphoneos' : 'iphonesimulator',
    '--show-sdk-path'], { encoding: 'utf8' }).stdout.trim();
  if (!sdkPath) {
    console.error('[ios] could not resolve the iOS SDK path (xcrun --show-sdk-path)');
    process.exit(2);
  }
  const triple = wantDevice ? 'arm64-apple-ios' : 'arm64-apple-ios-simulator';
  const minFlag = wantDevice ? '-mios-version-min=16.0' : '-mios-simulator-version-min=16.0';
  const glueSrc = path.join(compilerDir, 'vendor', 'skia_text_glue.cc');
  const glueObj = path.join(appDir, 'build', 'skia_text_glue.o');
  fs.mkdirSync(path.join(appDir, 'build'), { recursive: true });
  console.log('[ios] workaround: precompiling skia_text_glue.cc (compiler gap 1) ...');
  const cc = spawnSync('clang++', [
    '-target', triple, '-isysroot', sdkPath, minFlag, '-O2', '-ffp-contract=off', '-std=c++17',
    '-c', glueSrc,
    '-I', path.join(sdlDir, 'include'),
    '-I', path.join(sdlDir, 'include', 'SDL2'),
    '-I', path.join(sdlDir, 'include-config-release', 'SDL2'),
    '-I', path.join(btDir, 'skia-src'),
    '-I', path.join(compilerDir, 'vendor'),
    '-D', 'ASC_USE_SKIA=1', '-D', 'ASC_USE_WINDOW=1', '-D', 'ASC_HAVE_TEXT',
    '-D', 'SK_RELEASE=1', '-D', 'ASC_IOS=1',
    '-o', glueObj,
  ], { stdio: 'inherit' });
  if (cc.status !== 0) {
    console.error('[ios] workaround: skia_text_glue.cc failed to compile');
    process.exit(1);
  }
  const ar = spawnSync('ar', ['rcs', glueArchive, glueObj], { stdio: 'inherit' });
  if (ar.status !== 0) {
    console.error('[ios] workaround: could not write ' + glueArchive);
    process.exit(1);
  }
  console.log('[ios] workaround: wrote ' + glueArchive);
}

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
  // Workaround for compiler gap 2 (see the header): no iOS curl tree exists, and
  // the kit's URLRequest makes `--air-app` ask for one. Undefining the macro puts
  // the generated C on its honest no-backend path instead of failing to link.
  '--cflag', '-UASC_HAVE_CURL',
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
    if (!wantDevice) {
      const shot = path.join(appDir, 'ios-touch.png');
      const r = spawnSync('xcrun', ['simctl', 'io', 'booted', 'screenshot', shot], { encoding: 'utf8' });
      if (r.status === 0) console.log('[ios] screenshot ' + shot);
      else console.error('[ios] screenshot failed: ' + (r.stderr || '').trim());
    } else {
      console.log('[ios] devicectl has no screenshot channel -- the screen was checked by eye');
    }
    if (!keepRunning) {
      try { child.kill('SIGTERM'); } catch (e) { /* already gone */ }
    }
    fs.writeFileSync(path.join(appDir, 'ios-touch.console.txt'), out);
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
