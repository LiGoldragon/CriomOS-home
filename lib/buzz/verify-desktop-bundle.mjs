import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { brotliDecompressSync } from "node:zlib";

const [, , executable, target] = process.argv;
const binary = readFileSync(executable);
const route = String.raw`\/invite\/([\w.-]+)`;
let embedded = false;
for (const path of readdirSync(target, { recursive: true })) {
  if (!path.endsWith(".js") || !dirname(path).endsWith("/tauri-codegen-assets"))
    continue;
  const chunk = readFileSync(join(target, path));
  if (!brotliDecompressSync(chunk).includes(route)) continue;
  assert(binary.includes(chunk), "The patched JavaScript is not in the Buzz executable");
  embedded = true;
  console.log("Verified patched community link routing in the Buzz executable");
}
assert(embedded, "The community message invite route was not in the Tauri bundle");
