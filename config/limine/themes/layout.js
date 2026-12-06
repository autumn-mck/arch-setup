// Limine 12.x menu geometry (common/menu.c, common/lib/gterm.c): 18x32 px cells inside term_margin,
// help lines on rows 1 and 3, entry tree centred, countdown on row (rows - 2).
// URL params: ?m=<term_margin> ?seed=<n> ?preview
window.Layout = function ({ W = 2880, H = 1920, margin = 240, seed = 1 } = {}) {
  const P = new URLSearchParams(location.search);
  const M = +(P.get("m") ?? margin);
  const preview = P.has("preview");
  const CW = 18, CH = 32;
  const cols = Math.floor((W - 2 * M) / CW), rows = Math.floor((H - 2 * M) / CH);
  const ox = M + Math.floor(((W - 2 * M) - cols * CW) / 2);
  const oy = M + Math.floor(((H - 2 * M) - rows * CH) / 2);
  const cellX = c => ox + c * CW, rowY = r => oy + r * CH;
  const headerOffset = 2, helpRows = [1, 3], countdownRow = rows - 2;

  let s = +(P.get("seed") ?? seed);
  const rnd = () => { s |= 0; s = s + 0x6D2B79F5 | 0; let t = Math.imul(s ^ s >>> 15, 1 | s);
    t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; };
  const R = (a, b) => a + (b - a) * rnd();

  // preview: mock of Limine's text
  function mock({ fg = "#cad3f5", key = "#c6a0f6", bright = "#f5bde6", selFg = "#24273a",
                  font = '"mononoki", "IBM Plex Mono", monospace' } = {}) {
    if (!preview) return;
    const root = document.createElement("div");
    Object.assign(root.style, { position: "absolute", inset: 0, zIndex: 100, color: fg, fontFamily: font, whiteSpace: "pre" });
    document.body.appendChild(root);
    const put = (col, row, html) => { const d = document.createElement("div");
      Object.assign(d.style, { position: "absolute", left: cellX(col) + "px", top: rowY(row) + "px",
        height: CH + "px", lineHeight: CH + "px", fontSize: "29px" });
      d.innerHTML = html; root.appendChild(d); };
    const k = t => `<span style="color:${key}">${t}</span>`;
    const centred = (row, plain, html) => put(Math.floor((cols - plain.length) / 2), row, html);
    const entries = [["[-]", "Arch Linux"], [" ├──►", "linux-cachyos", true], [" ├──►", "linux-cachyos-lts"], [" └[+]", "Snapshots"]];
    const maxLen = Math.max(...entries.map(([g, n]) => g.length + n.length + 2));
    const prefix = cols > maxLen + 3 ? Math.floor((cols - maxLen - 3) / 2) : 1;
    const start = Math.max(Math.floor((rows - entries.length) / 2), 4 + headerOffset);
    entries.forEach(([g, n, sel], i) => put(prefix, start + i,
      g + (sel ? `<span style="background:${fg};color:${selFg}"> ${n} </span>` : ` ${n} `)));
    centred(helpRows[0], "ARROWS Select    ENTER Boot    E Edit", `${k("ARROWS")} Select    ${k("ENTER")} Boot    ${k("E")} Edit`);
    centred(helpRows[1], "S Firmware Setup    U UEFI Shell    B Blank Entry",
      `${k("S")} Firmware Setup    ${k("U")} UEFI Shell    ${k("B")} Blank Entry`);
    centred(countdownRow, "Booting automatically in 5...",
      `<span style="color:${key}">Booting automatically in <span style="color:${bright}">5</span>...</span>`);
  }

  return { cols, rows, cellX, rowY, R, mock };
};
