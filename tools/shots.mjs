// Screenshot harness (not shipped): shots.mjs <build dir> <screenshots dir> <temp dir>. Each scene runs the
// real build on a fixed map, moves enemies near the tank with the qa_ exports, then plays real commands. The
// page's own frames are switched off and its clock is stepped, so every run draws the same pictures.
import { spawn } from "node:child_process";
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
const [build, out, tmp] = process.argv.slice(2);
const FORWARD = 0, N = 6, E = 7, END = 10, START = 11, FIRE = 13;
const start = `press(${START}); go(0.5); g.qa_to_road(); go(3);`;
const fight = (z) => `${start} foe(0, 0, -4, 2); foe(1, 4, ${z}, 3); foe(2, -3, -3, 1); foe(3, 3, 3, 0);`;
const SCENES = [ // name, map seed, show the key panels, script
  ["01-title", 6, true, ""],
  ["02-keys", 1, true, `${start} press(${FORWARD}); go(1);`],
  ["03-fight", 1, false, `${fight(1)} press(${N}); go(1); press(${FIRE}); go(0.12);`],
  ["04-kill", 6, false, `${fight(0)} press(${E}); go(1); press(${FIRE}); go(0.42);`],
  ["05-enemy-turn", 4, false, `${fight(1)} press(${END}); go(0.55);`],
  ["06-destroyed", 3, false, `${start} for (let k = 0; k < 4; k++) { foe(k, 0, -2, 2); press(${N}); go(1); press(${FIRE}); go(2); if (k < 3) { press(${END}); go(3); } }`],
  ["cover", 1, false, `${fight(1)} press(${N}); go(1); press(${FIRE}); go(0.12);`],
];
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".png": "image/png" };
const server = http.createServer((q, r) => {
  const url = new URL(q.url, "http://x"), p = path.join(build, path.basename(url.pathname) || "index.html");
  if (!fs.existsSync(p)) { r.writeHead(404).end(); return; }
  let body = fs.readFileSync(p);
  if (p.endsWith("index.html")) {
    const seed = +url.searchParams.get("seed");
    body = body.toString().replace(/random_seed: \(\) => .*,\n/, `random_seed: () => ${seed * 7919},\n`)
      .replace("<head>", "<head><script>requestAnimationFrame = () => 0;</script><style>footer{display:none}</style>");
  }
  r.writeHead(200, { "content-type": TYPES[path.extname(p)] || "application/octet-stream" }).end(body);
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const profile = path.join(tmp, "profile");
const chrome = spawn("google-chrome", ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
try {
  let tab;
  for (let i = 0; i < 60 && !tab; i++) {
    await sleep(200);
    try {
      const port = fs.readFileSync(path.join(profile, "DevToolsActivePort"), "utf8").split("\n")[0];
      tab = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === "page");
    } catch { /* not up yet */ }
  }
  if (!tab) throw new Error("Chrome did not start");
  const ws = new WebSocket(tab.webSocketDebuggerUrl);
  await new Promise((r) => { ws.onopen = r; });
  let id = 0;
  const waiting = new Map();
  ws.onmessage = (m) => { const d = JSON.parse(m.data); if (d.id) waiting.get(d.id)(d.result ?? d.error); };
  const send = (method, params = {}) => new Promise((r) => { waiting.set(++id, r); ws.send(JSON.stringify({ id, method, params })); });
  const run = async (expression) => {
    const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description);
    return r.result.value;
  };
  await send("Page.enable");
  await send("Emulation.setDeviceMetricsOverride", { width: 960, height: 600, deviceScaleFactor: 1, mobile: false });
  for (const [name, seed, keys, script] of SCENES) {
    await send("Page.navigate", { url: `http://127.0.0.1:${server.address().port}/?seed=${seed}&scene=${name}` });
    await sleep(300);
    await run(`(async () => {
      while (!(window.odin && typeof memory !== "undefined" && memory.exports?.qa_advance && fontAdvance.length)) await new Promise((r) => setTimeout(r, 20));
      const g = memory.exports, press = g.press, go = g.qa_advance;
      const foe = (k, x, z, d) => { if (!g.qa_place_enemy(k, x, z, d)) throw new Error("no room for enemy " + k); };
      ${keys ? "" : "g.toggle_keys();"} ${script} fit(); go(0.02);
    })()`);
    const file = path.join(name === "cover" ? tmp : out, name + ".png");
    fs.writeFileSync(file, Buffer.from((await send("Page.captureScreenshot")).data, "base64"));
    await run("localStorage.clear()"); // toggle_keys is remembered
  }
  ws.close();
} finally {
  chrome.kill();
  await sleep(500);
  server.close();
}
process.exit(0);
