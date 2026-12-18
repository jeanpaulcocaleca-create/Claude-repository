// Copies prices, sizes, fees and schedule out of the website's CONFIG block so the
// backend always charges exactly what the page shows. Run: npm run sync
import { readFileSync, writeFileSync } from "node:fs";

const html = readFileSync(new URL("../site/index.html", import.meta.url), "utf8");
const start = html.indexOf("// === CONFIG START ==="), end = html.indexOf("// === CONFIG END ===");
if (start < 0 || end < 0) throw new Error("Could not find the CONFIG START / CONFIG END lines in site/index.html");
const CONFIG = new Function(html.slice(start, end) + "\nreturn CONFIG;")();

const out = { sizes: CONFIG.sizes, fees: CONFIG.fees, referral: CONFIG.referral, schedule: CONFIG.schedule };
writeFileSync(new URL("./config.generated.json", import.meta.url), JSON.stringify(out, null, 2) + "\n");
console.log("Synced " + out.sizes.length + " sizes: " + out.sizes.map(s => `${s.name} $${s.price}`).join(", "));
