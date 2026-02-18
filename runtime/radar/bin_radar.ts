/**
 * Sole executable entry for radar. Run via: pnpm exec tsx runtime/radar/bin_radar.ts
 * Do not import this file. Delegates to cli.main().
 */
import { main } from "./cli.js";

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
