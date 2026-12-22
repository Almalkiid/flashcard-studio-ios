// Bundles a generator with the plugin's source: node parity/build.mjs <plugin folder> <generator.ts> <output.cjs>
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const [plugin, entry, outfile] = process.argv.slice(2).map((path) => resolve(path));
const here = dirname(fileURLToPath(import.meta.url));
const esbuild = createRequire(join(plugin, "package.json"))("esbuild");
await esbuild.build({
    entryPoints: [entry],
    outfile,
    bundle: true,
    platform: "node",
    format: "cjs",
    alias: { src: join(plugin, "src"), obsidian: join(here, "obsidian.ts") },
    nodePaths: [join(plugin, "node_modules")],
    loader: { ".css": "empty", ".wasm": "empty" },
    tsconfigRaw: { compilerOptions: { target: "ES2022", useDefineForClassFields: true, jsx: "react-jsx" } },
    logLevel: "error",
});
