const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const [asarModule, vendor, packaged, claudeCode, keepAwakeRemoval, labelSeparation, labelSeparationSettings] =
  process.argv.slice(2);
const asar = require(asarModule);
const entries = (archive) => asar.listPackage(archive).sort();
const vendorEntries = entries(vendor);
assert.deepEqual(entries(packaged), vendorEntries, "ASAR entry list differs");

const vendorInitializer = "this.localBinaryInitPromise=null";
const localInitializer =
  "this.localBinaryInitPromise=this.initLocalBinary(" +
  JSON.stringify(claudeCode) +
  ")";
const keepAwake = JSON.parse(fs.readFileSync(keepAwakeRemoval, "utf8"));
const keepAwakeStart = keepAwake.call;
const labelSettings = JSON.parse(fs.readFileSync(labelSeparationSettings, "utf8"));
const labelSuffix = Buffer.from(
  "\n;(" + fs.readFileSync(labelSeparation, "utf8").trim() + "\n)(" +
    JSON.stringify(labelSettings) + ");\n",
);
let checkedPreloads = 0;
let changedManagers = 0;
let removedWakeLocks = 0;

for (const entry of vendorEntries) {
  const name = entry.slice(1);
  const before = asar.statFile(vendor, name, false);
  const after = asar.statFile(packaged, name, false);
  assert.equal(Boolean(after.files), Boolean(before.files), `${name}: directory`);
  assert.equal(after.link, before.link, `${name}: link target`);
  assert.equal(Boolean(after.unpacked), Boolean(before.unpacked), `${name}: unpacked`);
  assert.equal(Boolean(after.executable), Boolean(before.executable), `${name}: executable`);
  if (name === labelSettings.preload) {
    assert.ok(!before.files && !before.link && !before.unpacked, `${name}: packed preload`);
  }
  if (before.files || before.link) continue;

  const packagedScript = /\.[cm]?js$/.test(name) ? asar.extractFile(packaged, name, false) : null;
  if (packagedScript) {
    assert.ok(!packagedScript.includes(keepAwakeStart), `${name}: packaged wake-lock call remains`);
  }
  if (before.unpacked) {
    // Unpacked binaries get Nix's ELF fixups outside the archive.
    assert.equal(after.size, before.size, `${name}: archive metadata size`);
    const installed = fs.statSync(path.join(`${packaged}.unpacked`, name));
    assert.ok(installed.isFile() && installed.size > 0, `${name}: unpacked file`);
    if (packagedScript) {
      assert.ok(
        packagedScript.equals(asar.extractFile(vendor, name, false)),
        `${name}: unpacked script differs from vendor`,
      );
    }
    continue;
  }

  const vendorBytes = asar.extractFile(vendor, name, false);
  const packagedBytes = packagedScript ?? asar.extractFile(packaged, name, false);
  if (name === labelSettings.preload) {
    assert.ok(packagedBytes.equals(Buffer.concat([vendorBytes, labelSuffix])),
      `${name}: exact label-separation suffix`);
    checkedPreloads++;
    continue;
  }
  if (packagedBytes.equals(vendorBytes)) continue;
  assert.match(name, /^\.vite\/build\/index\.chunk-[\w-]+\.js$/, "modified packed entry");
  let expected = vendorBytes.toString("utf8");
  if (expected.includes(vendorInitializer)) {
    assert.equal(expected.split(vendorInitializer).length, 2, `${name}: vendor initializer`);
    expected = expected.replace(vendorInitializer, () => localInitializer);
    changedManagers++;
  }
  const start = expected.indexOf(keepAwakeStart);
  if (start !== -1) {
    const receiver = /(?<![\w$.])[$A-Z_a-z][\w$]*\.$/.exec(expected.slice(0, start));
    assert.ok(receiver, `${name}: vendor wake-lock receiver changed`);
    const end = start + keepAwakeStart.length;
    assert.equal(expected.indexOf(keepAwakeStart, end), -1, `${name}: multiple vendor wake-lock calls`);
    expected = expected.slice(0, receiver.index) + keepAwake.inert + expected.slice(end);
    removedWakeLocks++;
  }
  assert.ok(packagedBytes.equals(Buffer.from(expected)), `${name}: unexpected packed changes`);
}

assert.equal(changedManagers, 1, "exactly one packed manager must change");
assert.equal(removedWakeLocks, 1, "exactly one packed prevent-app-suspension call must be removed");

assert.equal(checkedPreloads, 1, "exactly one packed preload must carry label separation");
