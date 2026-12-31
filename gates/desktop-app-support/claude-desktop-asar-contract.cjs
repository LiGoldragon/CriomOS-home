const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const [asarModule, vendor, packaged, claudeCode, diagramPreload, diagramSettings, diagramMain,
  detachedTitle, detachedTitleSuffix] = process.argv.slice(2);
const asar = require(asarModule);
const entries = (archive) => asar.listPackage(archive).sort();
const vendorEntries = entries(vendor);
assert.deepEqual(entries(packaged), vendorEntries, "ASAR entry list differs");

const vendorInitializer = "this.localBinaryInitPromise=null";
const localInitializer =
  "this.localBinaryInitPromise=this.initLocalBinary(" +
  JSON.stringify(claudeCode) +
  ")";
const settings = JSON.parse(fs.readFileSync(diagramSettings, "utf8"));
const { manager } = JSON.parse(fs.readFileSync(detachedTitle, "utf8"));
const suffixes = new Map([[settings.preload, fs.readFileSync(diagramPreload)],
  [settings.main, fs.readFileSync(diagramMain)], [manager, fs.readFileSync(detachedTitleSuffix)]]);
assert.equal(suffixes.size, 3, "suffix entries must be distinct");
let checkedSuffixes = 0;
let changedManagers = 0;

for (const entry of vendorEntries) {
  const name = entry.slice(1);
  const before = asar.statFile(vendor, name, false);
  const after = asar.statFile(packaged, name, false);
  assert.equal(Boolean(after.files), Boolean(before.files), `${name}: directory`);
  assert.equal(after.link, before.link, `${name}: link target`);
  assert.equal(Boolean(after.unpacked), Boolean(before.unpacked), `${name}: unpacked`);
  assert.equal(Boolean(after.executable), Boolean(before.executable), `${name}: executable`);
  if (suffixes.has(name)) {
    assert.ok(!before.files && !before.link && !before.unpacked, `${name}: packed hook`);
  }
  if (before.files || before.link) continue;

  const packagedScript = /\.[cm]?js$/.test(name) ? asar.extractFile(packaged, name, false) : null;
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
  if (suffixes.has(name)) {
    assert.ok(packagedBytes.equals(Buffer.concat([vendorBytes, suffixes.get(name)])),
      `${name}: exact declared suffix`);
    checkedSuffixes++;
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
  assert.ok(packagedBytes.equals(Buffer.from(expected)), `${name}: unexpected packed changes`);
}

assert.equal(changedManagers, 1, "exactly one packed manager must change");

assert.equal(checkedSuffixes, suffixes.size, "every declared hook must carry its exact suffix");
