import "./styles.css";
import jsQR from "jsqr";
import { platform } from "@tauri-apps/plugin-os";
import { openUrl } from "@tauri-apps/plugin-opener";
import { save } from "@tauri-apps/plugin-dialog";
import { writeTextFile } from "@tauri-apps/plugin-fs";

const isMobile = ["android", "ios"].includes(platform());
const HISTORY_KEY = "qr-history";

const app = document.querySelector<HTMLDivElement>("#app")!;
const ico = (paths: string, cls = "h-5 w-5") =>
  `<svg viewBox="0 0 24 24" class="${cls}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`;

app.innerHTML = `
<div class="aurora hide-when-scanning" aria-hidden="true"></div>

<main class="relative mx-auto flex min-h-screen w-full max-w-md flex-col gap-5 px-5 pb-40 pt-[max(1.25rem,env(safe-area-inset-top))] text-white">
  <header class="hide-when-scanning glass flex items-center gap-3 rounded-full px-5 py-3">
    <span class="flex h-8 w-8 items-center justify-center rounded-full bg-gradient-to-br from-emerald-400 to-sky-500 text-slate-900">
      ${ico('<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M7 12h10"/>', "h-4 w-4")}
    </span>
    <h1 class="text-lg font-semibold tracking-tight">QR Luger - App</h1>
  </header>

  <section class="hide-when-scanning viewfinder glass">
    <video id="cam" playsinline muted class="hidden h-full w-full object-cover"></video>
    <div class="idle">
      ${ico('<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M7 12h10"/>', "h-14 w-14 opacity-70")}
      <span>Valmis Tuvastama</span>
    </div>
    <i class="corner tl"></i><i class="corner tr"></i><i class="corner bl"></i><i class="corner br"></i>
  </section>

  <section id="resultBox" class="hide-when-scanning glass hidden space-y-3 rounded-3xl p-5">
    <span id="kind" class="badge"></span>
    <p id="result" class="break-all text-[15px] leading-relaxed text-white/90"></p>
    <div class="flex flex-wrap items-center gap-2">
      <button id="copy" class="btn chip">Copy</button>
      <button id="open" class="btn chip hidden !bg-sky-500/70">AVA LINK</button>
    </div>
    <div class="flex items-center gap-2">
      <select id="fmt" class="btn chip appearance-none !pr-4">
        <option value="txt">TXT</option>
        <option value="json">JSON</option>
        <option value="csv">CSV</option>
      </select>
      <button id="save" class="btn btn-primary chip">Salvesta Failina</button>
    </div>
  </section>

  <section class="hide-when-scanning glass rounded-3xl p-4">
    <div class="mb-2 flex items-center justify-between px-1">
      <h2 class="text-xs font-semibold uppercase tracking-widest text-white/50">Ajalugu</h2>
      <div class="flex gap-4">
        <button id="exportAll" class="text-xs text-white/60 hover:text-white">Exporti kõik</button>
        <button id="clear" class="text-xs text-white/60 hover:text-white">Puhasta</button>
      </div>
    </div>
    <ul id="history" class="space-y-2"></ul>
  </section>

  <p id="error" class="hide-when-scanning px-2 text-sm text-rose-300"></p>
</main>

<div class="scan-frame" aria-hidden="true">
  <i class="corner tl"></i><i class="corner tr"></i><i class="corner bl"></i><i class="corner br"></i>
  <p class="scan-hint glass">Suuna kaamera QR koodi suunas.</p>
</div>

<nav class="dock glass">
  <button id="scan" class="btn btn-primary hide-when-scanning">
    ${ico('<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M7 12h10"/>')}
    Skäneeri
  </button>
  <button id="stop" class="btn btn-danger hidden">
    ${ico('<path d="M18 6 6 18M6 6l12 12"/>')}
    Loobu
  </button>
  <label id="fileLabel" class="btn hide-when-scanning cursor-pointer">
    ${ico('<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.1-3.1a2 2 0 0 0-2.8 0L6 21"/>')}
    Pilt
    <input id="file" type="file" accept="image/*" class="hidden" />
  </label>
</nav>
`;

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const video = $<HTMLVideoElement>("cam");
const scanBtn = $<HTMLButtonElement>("scan");
const stopBtn = $<HTMLButtonElement>("stop");
const fileInput = $<HTMLInputElement>("file");
const resultBox = $("resultBox");
const resultEl = $("result");
const openBtn = $<HTMLButtonElement>("open");
const errorEl = $("error");
const kindEl = $("kind");
const historyEl = $("history");
const fmtSel = $<HTMLSelectElement>("fmt");

let stream: MediaStream | null = null;
let stopRequested = false;
let current = "";
let currentAt = "";

const isUrl = (s: string) => /^https?:\/\//i.test(s.trim());

type Entry = { text: string; at: string };

function kindOf(s: string): string {
  const t = s.trim();
  if (/^https?:\/\//i.test(t)) return "url";
  if (/^mailto:/i.test(t)) return "email";
  if (/^tel:/i.test(t)) return "phone";
  if (/^sms:/i.test(t)) return "sms";
  if (/^geo:/i.test(t)) return "location";
  if (/^WIFI:/i.test(t)) return "wifi";
  if (/^BEGIN:VCARD/i.test(t)) return "vcard";
  return "text";
}

function loadHistory(): Entry[] {
  try {
    const raw = JSON.parse(localStorage.getItem(HISTORY_KEY) ?? "[]") as unknown[];
    // migrate old string-only entries
    return raw.map((x) => (typeof x === "string" ? { text: x, at: "" } : (x as Entry)));
  } catch { return []; }
}
function saveHistory(list: Entry[]) {
  try { localStorage.setItem(HISTORY_KEY, JSON.stringify(list.slice(0, 30))); } catch { /* ignore */ }
}
function renderHistory() {
  historyEl.innerHTML = "";
  for (const item of loadHistory()) {
    const li = document.createElement("li");
    li.className = "cursor-pointer break-all rounded-lg bg-slate-800 px-3 py-2 text-sm text-slate-300 hover:bg-slate-700";
    li.textContent = item.text;
    li.onclick = () => showResult(item.text, false, item.at);
    historyEl.appendChild(li);
  }
}
function showResult(text: string, store = true, at = new Date().toISOString()) {
  current = text;
  currentAt = at;
  resultEl.textContent = text;
  kindEl.textContent = kindOf(text);
  resultBox.classList.remove("hidden");
  openBtn.classList.toggle("hidden", !isUrl(text));
  if (store) {
    saveHistory([{ text, at }, ...loadHistory().filter((x) => x.text !== text)]);
    renderHistory();
  }
}
function setError(msg = "") { errorEl.textContent = msg; }

/* ---------- Mobile: native scanner ---------- */
async function scanMobile() {
  const scanner = await import("@tauri-apps/plugin-barcode-scanner");
  let perm = await scanner.checkPermissions();
  if (perm !== "granted") perm = await scanner.requestPermissions();
  if (perm !== "granted") throw new Error("Kaamera luba tagasilükatud!");

  document.documentElement.classList.add("scanning");
  stopBtn.classList.remove("hidden");
  stopBtn.onclick = () => { scanner.cancel().catch(() => {}); };
  try {
    const res = await scanner.scan({ windowed: true, formats: [scanner.Format.QRCode] });
    showResult(res.content);
  } finally {
    document.documentElement.classList.remove("scanning");
    stopBtn.classList.add("hidden");
  }
}

/* ---------- Desktop: webview camera + jsQR ---------- */
function stopDesktop() {
  stopRequested = true;
  stream?.getTracks().forEach((t) => t.stop());
  stream = null;
  video.classList.add("hidden");
  stopBtn.classList.add("hidden");
  scanBtn.classList.remove("hidden");
}

async function scanDesktop() {
  stopRequested = false;
  stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
  video.srcObject = stream;
  await video.play();
  video.classList.remove("hidden");
  stopBtn.classList.remove("hidden");
  scanBtn.classList.add("hidden");
  stopBtn.onclick = stopDesktop;

  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d", { willReadFrequently: true })!;

  const tick = () => {
    if (stopRequested) return;
    if (video.readyState === video.HAVE_ENOUGH_DATA) {
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
      ctx.drawImage(video, 0, 0);
      const img = ctx.getImageData(0, 0, canvas.width, canvas.height);
      const code = jsQR(img.data, img.width, img.height);
      if (code?.data) {
        stopDesktop();
        showResult(code.data);
        return;
      }
    }
    requestAnimationFrame(tick);
  };
  tick();
}

/* ---------- Scan from image file (all platforms) ---------- */
async function scanImageFile(file: File) {
  const bmp = await createImageBitmap(file);
  const canvas = document.createElement("canvas");
  canvas.width = bmp.width;
  canvas.height = bmp.height;
  const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
  ctx.drawImage(bmp, 0, 0);
  const img = ctx.getImageData(0, 0, canvas.width, canvas.height);
  const code = jsQR(img.data, img.width, img.height);
  if (!code) throw new Error("QR Koodi ei leitud pildist!");
  showResult(code.data);
}

/* ---------- Save to file ---------- */
type Fmt = "txt" | "json" | "csv";
const MIME: Record<Fmt, string> = { txt: "text/plain", json: "application/json", csv: "text/csv" };

// Prefix formula-looking cells so spreadsheets don't execute scanned content
const csvCell = (v: string) => `"${(/^[=+\-@\t\r]/.test(v) ? "'" + v : v).replace(/"/g, '""')}"`;

function serialize(entries: Entry[], fmt: Fmt): string {
  const rows = entries.map((e) => ({ scanned_at: e.at, type: kindOf(e.text), content: e.text }));
  if (fmt === "json") return JSON.stringify(rows.length === 1 ? rows[0] : rows, null, 2) + "\n";
  if (fmt === "csv") {
    const lines = rows.map((r) => [r.scanned_at, r.type, r.content].map(csvCell).join(","));
    return ["scanned_at,type,content", ...lines].join("\n") + "\n";
  }
  return rows
    .map((r) => `Scanned: ${r.scanned_at || "-"}\nType: ${r.type}\nContent:\n${r.content}\n`)
    .join("\n");
}

async function saveEntries(entries: Entry[], baseName: string) {
  if (!entries.length) return;
  const fmt = fmtSel.value as Fmt;
  const data = serialize(entries, fmt);
  const fileName = `${baseName}.${fmt}`;
  try {
    const path = await save({
      defaultPath: fileName,
      filters: [{ name: fmt.toUpperCase(), extensions: [fmt] }],
    });
    if (!path) return; // cancelled
    await writeTextFile(path, data);
  } catch (err) {
    // Fallback (mainly mobile): hand the file to the system share sheet
    const file = new File([data], fileName, { type: MIME[fmt] });
    if (navigator.canShare?.({ files: [file] })) {
      await navigator.share({ files: [file] });
    } else {
      throw err;
    }
  }
}

const stamp = () => new Date().toISOString().slice(0, 19).replace(/[:T]/g, "-");

/* ---------- Wiring ---------- */
scanBtn.onclick = async () => {
  setError();
  try {
    if (isMobile) await scanMobile();
    else await scanDesktop();
  } catch (e) {
    setError(e instanceof Error ? e.message : String(e));
    if (!isMobile) stopDesktop();
  }
};

fileInput.onchange = async () => {
  setError();
  const f = fileInput.files?.[0];
  if (!f) return;
  try { await scanImageFile(f); }
  catch (e) { setError(e instanceof Error ? e.message : String(e)); }
  fileInput.value = "";
};

$("copy").onclick = () => navigator.clipboard?.writeText(current).catch(() => {});
openBtn.onclick = () => { if (isUrl(current)) openUrl(current.trim()).catch((e) => setError(String(e))); };
$("save").onclick = async () => {
  setError();
  try { await saveEntries([{ text: current, at: currentAt }], `qr-${stamp()}`); }
  catch (e) { setError(e instanceof Error ? e.message : String(e)); }
};
$("exportAll").onclick = async () => {
  setError();
  try { await saveEntries(loadHistory(), `qr-history-${stamp()}`); }
  catch (e) { setError(e instanceof Error ? e.message : String(e)); }
};
$("clear").onclick = () => { saveHistory([]); renderHistory(); };

renderHistory();
