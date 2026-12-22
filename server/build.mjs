// Builds the server: dist/node.mjs for Node and dist/worker.js for Workers.
//
//   node build.mjs          both
//   node build.mjs worker   the Worker only (wrangler's build command)
//
// Inside Multifactor's own repository the samples use the SDK as it is
// there (sdks/typescript), so its tests always run the SDK's latest code.
// Anywhere else, `multifactor` is the package from npm.

import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const here = dirname(fileURLToPath(import.meta.url));
const repoSdk = join(here, "..", "..", "..", "typescript", "src", "index.ts");

/** `multifactor` → the repository's SDK, when this folder is in it. */
const repoSdkPlugin = {
  name: "repo-sdk",
  setup(builder) {
    if (!existsSync(repoSdk)) return;
    builder.onResolve({ filter: /^multifactor$/ }, () => ({ path: repoSdk }));
  },
};

const only = process.argv[2];
const common = {
  bundle: true,
  format: "esm",
  target: "es2022",
  sourcemap: true,
  logLevel: "warning",
  plugins: [repoSdkPlugin],
};

await Promise.all([
  only === "worker"
    ? null
    : build({
        ...common,
        entryPoints: [join(here, "src", "node.ts")],
        outfile: join(here, "dist", "node.mjs"),
        platform: "node",
      }),
  build({
    ...common,
    entryPoints: [join(here, "src", "worker.ts")],
    outfile: join(here, "dist", "worker.js"),
    platform: "neutral",
    conditions: ["workerd", "worker", "browser"],
    mainFields: ["module", "main"],
  }),
]);
