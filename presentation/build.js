// Builds the pre-sales deck in English and in Brazilian Portuguese.
//   npm install
//   npm run build            # both languages
//   node build.js en         # one language: en or pt-BR
//   node build.js --collect  # list English strings that i18n/pt-BR.json does not translate
// Slide text is written in English here. i18n/<lang>.json maps each English
// string to its translation; the build fails if one is missing.
const fs = require("fs");
const path = require("path");
const pptxgen = require("pptxgenjs");
const sharp = require("sharp");
const JSZip = require("jszip");

const ROOT = path.resolve(__dirname, "..");
const ICONS = path.join(__dirname, "node_modules/@carbon/icons/svg/32");
const LANGS = {
  en: { file: "vault-enterprise-icp-brasil-demo.pptx", lang: "en-US" },
  "pt-BR": { file: "vault-enterprise-icp-brasil-demo.pt-BR.pptx", lang: "pt-BR" },
};

// IBM Carbon palette
const HEX = {
  gray100: "161616", gray80: "393939", gray70: "525252", gray10: "F4F4F4", white: "FFFFFF",
  blue60: "0F62FE", blue70: "0043CE", teal50: "009D9A", purple60: "8A3FFC", cyan50: "1192E8", green50: "24A148",
};
const THEME = {
  name: "IBM Carbon",
  headFontFace: "IBM Plex Sans Light",
  bodyFontFace: "IBM Plex Sans",
  colors: {
    dk1: HEX.gray100, lt1: HEX.white, dk2: HEX.gray70, lt2: HEX.gray10,
    accent1: HEX.blue60, accent2: HEX.blue70, accent3: HEX.teal50, accent4: HEX.purple60,
    accent5: HEX.cyan50, accent6: HEX.green50, hlink: HEX.blue60, folHlink: HEX.purple60,
  },
};

async function icon(name, color = "FFFFFF") {
  let svg = fs.readFileSync(path.join(ICONS, name + ".svg"), "utf8");
  svg = svg.replace("<svg ", `<svg fill="#${color}" width="256" height="256" `);
  const buf = await sharp(Buffer.from(svg)).png().toBuffer();
  return "image/png;base64," + buf.toString("base64");
}

// pptxgenjs writes Office's stock colours into the theme. Replace the colour
// scheme with THEME's, and drop the folder entries it adds to the ZIP.
async function applyTheme(file) {
  const zip = await JSZip.loadAsync(fs.readFileSync(file));
  const part = "ppt/theme/theme1.xml";
  const scheme = Object.entries(THEME.colors).map(([k, v]) => `<a:${k}><a:srgbClr val="${v}"/></a:${k}>`).join("");
  let xml = await zip.file(part).async("string");
  xml = xml.replace(/<a:clrScheme [^>]*>[\s\S]*?<\/a:clrScheme>/, `<a:clrScheme name="${THEME.name}">${scheme}</a:clrScheme>`)
    .replace(/(<a:theme [^>]*name=")[^"]*"/, `$1${THEME.name}"`);
  zip.file(part, xml);
  for (const name of Object.keys(zip.files)) if (zip.files[name].dir) delete zip.files[name];
  fs.writeFileSync(file, await zip.generateAsync({ type: "nodebuffer", compression: "DEFLATE" }));
}

function translator(lang, missing, collect) {
  const dict = lang === "en" ? null : JSON.parse(fs.readFileSync(path.join(__dirname, "i18n", lang + ".json"), "utf8"));
  const one = (str) => {
    const [, lead, core, trail] = str.match(/^(\s*)([\s\S]*?)(\s*)$/);
    if (!/[A-Za-z]/.test(core)) return str;
    if (!dict) { if (collect) missing.add(core); return str; }
    if (!(core in dict)) { missing.add(core); return str; }
    return lead + dict[core] + trail;
  };
  return (t) => (typeof t === "string" ? one(t) : Array.isArray(t) ? t.map((r) => ({ ...r, text: one(r.text) })) : t);
}

async function build(lang, collect) {
  const strings = new Set();
  const tr = translator(collect ? "en" : lang, strings, collect);
  const pres = new pptxgen();
  // Translate everything a slide receives: text, runs, notes and alt text.
  const addSection = pres.addSection.bind(pres);
  pres.addSection = (o) => addSection({ ...o, title: tr(o.title) });
  const addSlideRaw = pres.addSlide.bind(pres);
  pres.addSlide = (o) => {
    const sl = addSlideRaw({ ...o, sectionTitle: tr(o.sectionTitle) });
    const at = sl.addText.bind(sl), an = sl.addNotes.bind(sl), ai = sl.addImage.bind(sl);
    sl.addText = (t, op) => at(tr(t), { lang: LANGS[lang].lang, ...op });
    sl.addNotes = (t) => an(tr(t));
    sl.addImage = (op) => ai(op.altText ? { ...op, altText: tr(op.altText) } : op);
    return sl;
  };
  pres.layout = "LAYOUT_WIDE"; // 13.333 x 7.5
  pres.theme = { headFontFace: THEME.headFontFace, bodyFontFace: THEME.bodyFontFace };
  pres.title = tr("HashiCorp Vault Enterprise: secrets, PKI and ICP-Brasil certificates");
  pres.subject = tr("Vault Enterprise pre-sales demo");
  pres.author = "HashiCorp, an IBM company";
  pres.company = "IBM";
  const C = pres.SchemeColor;

  const footer = (dark) => [
    { text: { text: "IBM", options: { x: 0.6, y: 6.95, w: 0.6, h: 0.3, fontSize: 11, bold: true, fontFace: "IBM Plex Sans", color: dark ? C.background1 : C.text1, margin: 0 } } },
    { text: { text: "HashiCorp Vault Enterprise", options: { x: 1.15, y: 6.95, w: 4, h: 0.3, fontSize: 10, fontFace: "IBM Plex Sans", color: dark ? C.background2 : C.text2, margin: 0 } } },
  ];
  const slideNum = (dark) => ({ x: 12.2, y: 6.95, w: 0.55, h: 0.3, fontSize: 10, fontFace: "IBM Plex Sans", color: dark ? C.background2 : C.text2, align: "right" });

  pres.defineSlideMaster({
    title: "Title",
    background: { color: C.text1 },
    objects: [
      ...footer(true),
      { placeholder: { options: { name: "title", type: "title", align: "left", x: 0.6, y: 1.9, w: 10.5, h: 2.4, fontSize: 44, color: C.background1, valign: "bottom", margin: 0 }, text: "" } },
      { placeholder: { options: { name: "body", type: "body", align: "left", x: 0.6, y: 4.6, w: 10.5, h: 1.2, fontSize: 20, color: C.background2, valign: "top", margin: 0, fontFace: "IBM Plex Sans" }, text: "" } },
    ],
  });
  pres.defineSlideMaster({
    title: "Section",
    background: { color: C.accent1 },
    objects: [
      ...footer(true),
      { placeholder: { options: { name: "body", type: "body", align: "left", x: 0.6, y: 1.6, w: 4, h: 0.6, fontSize: 20, color: C.background1, margin: 0, fontFace: "IBM Plex Mono" }, text: "" } },
      { placeholder: { options: { name: "title", type: "title", align: "left", x: 0.6, y: 2.4, w: 10.5, h: 2.6, fontSize: 48, color: C.background1, valign: "top", margin: 0 }, text: "" } },
    ],
    slideNumber: slideNum(true),
  });
  pres.defineSlideMaster({
    title: "Content",
    background: { color: C.background1 },
    objects: [
      ...footer(false),
      { placeholder: { options: { name: "title", type: "title", align: "left", x: 0.6, y: 0.45, w: 12.1, h: 0.95, fontSize: 36, color: C.text1, valign: "top", margin: 0 }, text: "" } },
    ],
    slideNumber: slideNum(false),
  });
  pres.defineSlideMaster({
    title: "Content gray",
    background: { color: C.background2 },
    objects: [
      ...footer(false),
      { placeholder: { options: { name: "title", type: "title", align: "left", x: 0.6, y: 0.45, w: 12.1, h: 0.95, fontSize: 36, color: C.text1, valign: "top", margin: 0 }, text: "" } },
    ],
    slideNumber: slideNum(false),
  });

  let n = 0;
  const T = (s, text, opts) => s.addText(text, { isTextBox: true, margin: 0, fontFace: "IBM Plex Sans", color: C.text1, valign: "top", objectName: `text-${++n}`, ...opts });
  const tile = async (s, x, y, name, size = 0.7, fill = C.accent1) => {
    s.addShape(pres.shapes.RECTANGLE, { x, y, w: size, h: size, fill: { color: fill }, line: { type: "none" }, objectName: `tile-${++n}` });
    const pad = size * 0.2;
    s.addImage({ data: await icon(name), x: x + pad, y: y + pad, w: size - 2 * pad, h: size - 2 * pad, altText: name.replace(/-+/g, " "), objectName: `icon-${n}` });
  };
  const card = (s, x, y, w, h, fill = C.background2) =>
    s.addShape(pres.shapes.RECTANGLE, { x, y, w, h, fill: { color: fill }, line: { type: "none" }, objectName: `card-${++n}` });

  // ---------- 1. Title ----------
  pres.addSection({ title: "Opening" });
  let s = pres.addSlide({ masterName: "Title", sectionTitle: "Opening" });
  s.addText("Secrets, certificates and ICP-Brasil identities, managed as code", { placeholder: "title" });
  s.addText("HashiCorp Vault Enterprise: live demo and value discussion", { placeholder: "body" });
  T(s, "HashiCorp, an IBM company", { x: 0.6, y: 0.6, w: 5, h: 0.4, fontSize: 14, color: C.background2 });
  s.addNotes("Open with the outcome: in 45 minutes the audience will see one application receive an ICP-Brasil A1 certificate, a short-lived TLS certificate and a dynamic database password from Vault, without the application ever logging in to Vault. Then we discuss what Vault Enterprise adds for production and agree on a proof of value.");

  // ---------- 2. Agenda ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Opening" });
  s.addText("Agenda", { placeholder: "title" });
  const agenda = [
    ["01", "The challenge", "Static credentials, manual certificates and A1 files on shared drives"],
    ["02", "Introducing Vault Enterprise", "Identity-based secrets management, and why it fits this problem"],
    ["03", "The demo", "One application, three Vault workflows, four runtimes"],
    ["04", "Vault Enterprise in production", "The production problems Enterprise features solve"],
    ["05", "Business value and compliance", "Risk, effort and audit, mapped to LGPD and ICP-Brasil"],
    ["06", "Proof of value", "A four-week plan with your applications and success criteria"],
  ];
  agenda.forEach(([num, head, desc], i) => {
    const y = 1.6 + i * 0.82;
    T(s, num, { x: 0.6, y, w: 1.1, h: 0.7, fontSize: 32, fontFace: "IBM Plex Mono", color: C.accent1 });
    T(s, head, { x: 1.8, y: y + 0.02, w: 10.5, h: 0.4, fontSize: 20, bold: true });
    T(s, desc, { x: 1.8, y: y + 0.42, w: 10.5, h: 0.35, fontSize: 14, color: C.text2 });
  });
  s.addNotes("Six parts. The demo is the centre of the session; the Enterprise discussion follows naturally from what the demo already needs, such as namespaces.");

  // ---------- 3. Section: challenge ----------
  pres.addSection({ title: "The challenge" });
  s = pres.addSlide({ masterName: "Section", sectionTitle: "The challenge" });
  s.addText("01", { placeholder: "body" });
  s.addText("The challenge", { placeholder: "title" });

  // ---------- 4. Problems ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "The challenge" });
  s.addText("Manual processes cannot keep up with secrets", { placeholder: "title" });
  const problems = [
    ["password", "Static database passwords", "Shared by applications and people, stored in config files and pipelines, and rarely rotated because rotation breaks things."],
    ["certificate", "Certificates tracked by hand", "Spreadsheets and calendar reminders. One missed renewal becomes an outage, and lifetimes keep getting shorter."],
    ["identification", "ICP-Brasil A1 files everywhere", "The company's legal signing identity travels as a .pfx file and a password over e-mail and file shares."],
    ["cloud--auditing", "No single audit trail", "Nobody can say who read which secret, when and from where, which is the first question an auditor or the ANPD asks."],
  ];
  for (const [i, [ic, head, desc]] of problems.entries()) {
    const x = 0.6 + (i % 2) * 6.2, y = 1.75 + Math.floor(i / 2) * 2.45;
    card(s, x, y, 5.9, 2.15);
    await tile(s, x + 0.35, y + 0.35, ic);
    T(s, head, { x: x + 1.3, y: y + 0.38, w: 4.3, h: 0.45, fontSize: 20, bold: true });
    T(s, desc, { x: x + 1.3, y: y + 0.88, w: 4.3, h: 1.15, fontSize: 14, color: C.text2 });
  }
  s.addNotes("Ask the customer which of these four is most painful today. In Brazil the A1 certificate point usually lands hardest: the e-CNPJ A1 is the company's legal signature, and it is often a file that several people hold.");

  // ---------- 5. Why now ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "The challenge" });
  s.addText("Why now: shorter lifetimes and costlier breaches", { placeholder: "title" });
  T(s, "Maximum public TLS certificate lifetime (CA/Browser Forum ballot SC-081)", { x: 0.6, y: 1.7, w: 7.4, h: 0.4, fontSize: 14, bold: true, color: C.text2 });
  [["200", "days", "since March 2026"], ["100", "days", "from March 2027"], ["47", "days", "from March 2029"]].forEach(([big, unit, when], i) => {
    const x = 0.6 + i * 2.5;
    T(s, [{ text: big, options: { fontSize: 60, color: i === 2 ? C.accent1 : C.text1, fontFace: "IBM Plex Sans Light" } }, { text: " " + unit, options: { fontSize: 18, color: C.text2 } }],
      { x, y: 2.25, w: 2.4, h: 1.1, valign: "bottom" });
    T(s, when, { x, y: 3.45, w: 2.3, h: 0.4, fontSize: 14, color: C.text2 });
  });
  T(s, "At 47 days, a company with 2,000 certificates renews about 40 every business day. Only automation keeps up.", { x: 0.6, y: 4.3, w: 7.1, h: 1.0, fontSize: 16 });
  card(s, 8.6, 1.7, 4.1, 4.6, C.text1);
  T(s, "USD 4.44M", { x: 8.95, y: 2.05, w: 3.6, h: 1.0, fontSize: 44, color: C.background1, fontFace: "IBM Plex Sans Light" });
  T(s, "Global average cost of a data breach", { x: 8.95, y: 3.1, w: 3.5, h: 0.7, fontSize: 16, color: C.background1 });
  T(s, "Compromised credentials remain one of the most common initial attack vectors.", { x: 8.95, y: 3.95, w: 3.4, h: 1.2, fontSize: 14, color: C.background2 });
  T(s, "Source: IBM Cost of a Data Breach Report 2025", { x: 8.95, y: 5.65, w: 3.5, h: 0.4, fontSize: 10, color: C.background2 });
  s.addNotes("The CA/Browser Forum approved ballot SC-081 in 2025: 200 days from 15 March 2026, 100 days from 15 March 2027, 47 days from 15 March 2029. That applies to public TLS, but internal PKI follows the same direction, and the demo issues certificates that live for one minute. The breach figure is from IBM's Cost of a Data Breach Report 2025; check the latest edition before presenting.");

  // ---------- Section: introducing Vault Enterprise ----------
  pres.addSection({ title: "Introducing Vault Enterprise" });
  s = pres.addSlide({ masterName: "Section", sectionTitle: "Introducing Vault Enterprise" });
  s.addText("02", { placeholder: "body" });
  s.addText("Introducing Vault Enterprise", { placeholder: "title" });

  // ---------- What Vault Enterprise is ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Introducing Vault Enterprise" });
  s.addText("Vault Enterprise: identity-based secrets management", { placeholder: "title" });
  T(s, "One platform that authenticates every person and machine, authorizes it with policy, delivers what it needs just in time, and records every request.", { x: 0.6, y: 1.5, w: 11.8, h: 0.7, fontSize: 16, color: C.text2 });
  const lifecycle = [
    ["user--multiple", "Identities", "Applications, people, pipelines and cloud workloads"],
    ["fingerprint-recognition", "Authenticate", "AppRole, Kubernetes, OIDC, cloud IAM, certificates"],
    ["policy", "Authorize", "Policies grant only what each identity needs"],
    ["api--key", "Deliver", "Secrets, certificates and encryption, on demand"],
    ["cloud--auditing", "Audit", "Every request logged: who, what and when"],
  ];
  for (const [i, [ic, head, desc]] of lifecycle.entries()) {
    const x = 0.6 + i * 2.475;
    card(s, x, 2.25, 2.2, 2.55);
    await tile(s, x + 0.25, 2.5, ic, 0.6, i === 4 ? C.accent2 : C.accent1);
    T(s, head, { x: x + 0.25, y: 3.25, w: 1.85, h: 0.4, fontSize: 18, bold: true });
    T(s, desc, { x: x + 0.25, y: 3.68, w: 1.85, h: 1.05, fontSize: 14, color: C.text2 });
    if (i < lifecycle.length - 1) s.addShape(pres.shapes.LINE, { x: x + 2.22, y: 3.45, w: 0.23, h: 0, line: { color: C.accent1, width: 1.5, endArrowType: "triangle" }, objectName: `life-arrow-${i}` });
  }
  const manages = [
    ["password", "Secrets management", "Static secrets in KV, and dynamic credentials for databases and clouds that expire on their own"],
    ["certificate", "PKI and certificates", "Private CAs as code. Short-lived certificates issued and renewed automatically"],
    ["locked", "Data protection", "Encryption as a service, and with Advanced Data Protection, tokenization and KMIP"],
  ];
  for (const [i, [ic, head, desc]] of manages.entries()) {
    const x = 0.6 + i * 4.1;
    await tile(s, x, 5.1, ic, 0.5, C.text1);
    T(s, head, { x: x + 0.7, y: 5.08, w: 3.15, h: 0.4, fontSize: 16, bold: true });
    T(s, desc, { x: x + 0.7, y: 5.48, w: 3.25, h: 1.2, fontSize: 14, color: C.text2 });
  }
  s.addNotes("Position Vault as the identity-based control plane for secrets. Nothing gets a secret without an identity, a policy that allows it, and an audit record. Everything the demo shows is one of these five steps. Vault Enterprise is the same product the community uses, with the features large organizations need on top, and HashiCorp, an IBM company, behind it with support.");

  // ---------- Why enterprise-grade solves this ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Introducing Vault Enterprise" });
  s.addText("Why enterprise-grade secrets management solves this", { placeholder: "title" });
  T(s, "Today", { x: 0.6, y: 1.5, w: 5, h: 0.35, fontSize: 14, bold: true, color: C.text2 });
  T(s, "With Vault Enterprise", { x: 6.4, y: 1.5, w: 6, h: 0.35, fontSize: 14, bold: true, color: C.accent1 });
  const fixes = [
    ["Static database passwords", "shared and rarely rotated", "data--base", "Dynamic credentials", "a unique database user per lease, revoked automatically"],
    ["Certificates tracked by hand", "renewals missed, outages follow", "certificate", "Automated PKI", "short-lived certificates issued and renewed with no tickets"],
    ["A1 files on shared drives", "the legal signature in many hands", "identification", "One protected copy", "encrypted, versioned, readable only by policy, with approvals"],
    ["No single audit trail", "no answer for the auditor", "cloud--auditing", "Audit by default", "every read, issue and login tied to an identity"],
  ];
  for (const [i, [prob, probSub, ic, fix, fixSub]] of fixes.entries()) {
    const y = 1.95 + i * 0.95;
    card(s, 0.6, y, 5.4, 0.8);
    T(s, [{ text: prob, options: { bold: true } }, { text: "  " + probSub, options: { color: C.text2 } }], { x: 0.85, y, w: 5.05, h: 0.8, fontSize: 14, valign: "middle" });
    s.addShape(pres.shapes.LINE, { x: 6.05, y: y + 0.4, w: 0.3, h: 0, line: { color: C.accent1, width: 1.5, endArrowType: "triangle" }, objectName: `fix-arrow-${i}` });
    await tile(s, 6.4, y + 0.1, ic, 0.6);
    T(s, [{ text: fix, options: { bold: true } }, { text: "  " + fixSub, options: { color: C.text2 } }], { x: 7.2, y, w: 5.5, h: 0.8, fontSize: 14, valign: "middle" });
  }
  card(s, 0.6, 5.85, 12.1, 0.8, C.text1);
  T(s, [{ text: "Enterprise grade:  ", options: { bold: true } }, { text: "high availability and replication across regions, HSM and FIPS 140-3 key protection, a namespace for every team, and 24x7 support." }],
    { x: 0.9, y: 5.85, w: 11.6, h: 0.8, fontSize: 14, color: C.background1, valign: "middle" });
  s.addNotes("This is the bridge from the problems on slide 4 to the demo. Each row on the right is something the audience is about to see working. The dark bar is why Enterprise and not a self-built tool or the community edition: the scenario involves the company's legal signature and production databases, so the platform itself has to be resilient, compliant and supported.");

  // ---------- Section: demo ----------
  pres.addSection({ title: "The demo" });
  s = pres.addSlide({ masterName: "Section", sectionTitle: "The demo" });
  s.addText("03", { placeholder: "body" });
  s.addText("The demo", { placeholder: "title" });

  // ---------- 7. Three workflows ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "The demo" });
  s.addText("One application, three Vault workflows", { placeholder: "title" });
  const flows = [
    ["identification", C.accent3, "ICP-Brasil A1 certificate", "KV secrets engine", ["Certificate, keys and CA chain in one versioned secret", "A separate policy reads metadata only, never the key", "Update once; every runtime picks it up"], "Versioned", "no lease"],
    ["certificate", C.accent1, "Service TLS certificate", "PKI secrets engine", ["Root and intermediate CA built by Terraform", "Issued on demand by the demo-server role", "Replaced before expiry, with no restart"], "1 min", "certificate lifetime"],
    ["data--base", C.accent4, "PostgreSQL credential", "Database secrets engine", ["A new database user for every lease", "Revoked automatically when the lease ends", "Revoke early and a new one arrives in seconds"], "2 min", "credential lifetime"],
  ];
  for (const [i, [ic, col, head, engine, bullets, big, small]] of flows.entries()) {
    const x = 0.6 + i * 4.1;
    card(s, x, 1.7, 3.8, 4.85);
    await tile(s, x + 0.35, 2.0, ic, 0.7, col);
    T(s, head, { x: x + 0.35, y: 2.9, w: 3.2, h: 0.45, fontSize: 20, bold: true });
    T(s, engine, { x: x + 0.35, y: 3.35, w: 3.2, h: 0.35, fontSize: 14, color: C.text2 });
    T(s, bullets.map((b, j) => ({ text: b, options: { bullet: true, breakLine: j < bullets.length - 1, paraSpaceAfter: 4 } })), { x: x + 0.35, y: 3.8, w: 3.2, h: 1.6, fontSize: 14 });
    T(s, [{ text: big, options: { fontSize: 28, color: col, fontFace: "IBM Plex Sans Light" } }, { text: "  " + small, options: { fontSize: 12, color: C.text2 } }], { x: x + 0.35, y: 5.65, w: 3.3, h: 0.6, valign: "bottom" });
  }
  s.addNotes("Three cards on one page. Vault stores the ICP-Brasil certificate; it does not issue it. An accredited AC issues A1 certificates. The TLS certificate and the database user are created by Vault on demand and expire on their own.");

  // ---------- 8. Architecture ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "The demo" });
  s.addText("The application never logs in to Vault", { placeholder: "title" });
  const diagram = await sharp(path.join(ROOT, "assets/architecture-podman.svg"), { density: 192 }).png().toBuffer();
  s.addImage({ data: "image/png;base64," + diagram.toString("base64"), x: 0.6, y: 1.65, w: 7.9, h: 4.74, altText: "Podman lab architecture: Vault Enterprise namespace demo, Vault Agent rendering db.json, tls.json and icp.json to a shared volume read by the app, and PostgreSQL" });
  const arch = [
    ["security", "A renderer authenticates", "Vault Agent, Nomad or the Vault Secrets Operator logs in and fetches the secrets."],
    ["document--security", "Secrets arrive as files", "db.json, tls.json and icp.json. The application re-reads them on every refresh."],
    ["application", "No SDK, no code change", "Existing applications adopt Vault without a rewrite."],
  ];
  for (const [i, [ic, head, desc]] of arch.entries()) {
    const y = 1.7 + i * 1.6;
    await tile(s, 8.9, y, ic, 0.6);
    T(s, head, { x: 9.7, y: y - 0.02, w: 3.1, h: 0.4, fontSize: 16, bold: true });
    T(s, desc, { x: 9.7, y: y + 0.4, w: 3.1, h: 1.0, fontSize: 14, color: C.text2 });
  }
  s.addNotes("This is the Podman version. Terraform configures everything inside the Vault namespace demo. Vault Agent logs in with AppRole, renders three JSON files to a shared volume, and the Python application only reads files. That pattern is what lets legacy applications use Vault.");

  // ---------- 9. Four runtimes ----------
  s = pres.addSlide({ masterName: "Content gray", sectionTitle: "The demo" });
  s.addText("Same Vault configuration, four runtimes", { placeholder: "title" });
  const runtimes = [
    ["container-software", "Podman or Docker", "Vault Agent", "AppRole"],
    ["flow", "HashiCorp Nomad", "Nomad template stanza", "Nomad Vault token"],
    ["kubernetes", "Kubernetes", "Vault Secrets Operator", "Kubernetes auth"],
    ["cloud-services", "Amazon EKS and RDS", "Vault Secrets Operator", "Kubernetes auth"],
  ];
  for (const [i, [ic, head, how, auth]] of runtimes.entries()) {
    const x = 0.6 + i * 3.08;
    card(s, x, 1.7, 2.85, 3.6, C.background1);
    await tile(s, x + 0.3, 2.0, ic);
    T(s, head, { x: x + 0.3, y: 2.9, w: 2.35, h: 0.75, fontSize: 18, bold: true });
    T(s, "Delivers secrets", { x: x + 0.3, y: 3.65, w: 2.35, h: 0.3, fontSize: 12, color: C.text2 });
    T(s, how, { x: x + 0.3, y: 3.95, w: 2.35, h: 0.5, fontSize: 14 });
    T(s, "Authenticates with", { x: x + 0.3, y: 4.45, w: 2.35, h: 0.3, fontSize: 12, color: C.text2 });
    T(s, auth, { x: x + 0.3, y: 4.75, w: 2.4, h: 0.5, fontSize: 14 });
  }
  T(s, "One Terraform configuration builds the namespace, PKI, KV secret, database engine, policies and auth methods for every runtime. The application image does not change.", { x: 0.6, y: 5.6, w: 11.8, h: 0.8, fontSize: 16 });
  s.addNotes("Pick the runtime that matches the customer's estate. Everything in Vault is the same Terraform. Diagrams for each runtime are in the repository's assets folder.");

  // ---------- 10. Demo script ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "The demo" });
  s.addText("What to watch during the demo", { placeholder: "title" });
  const steps = [
    ["Open the UI", "Three cards: ICP-Brasil A1, service TLS and PostgreSQL. Each card checks the profile it shows."],
    ["Watch TLS rotate", "The certificate lives one minute. The card turns yellow for the last 10 seconds, then green again."],
    ["Revoke the lease", "vault lease revoke on the database lease. A new user appears in seconds, with no restart."],
    ["Least privilege", "The icp-metadata-reader policy lists the A1 metadata but is denied the private key."],
    ["Show the code", "Terraform for the namespace, mounts and policies. Everything you saw is reviewable."],
  ];
  steps.forEach(([head, desc], i) => {
    const x = 0.6 + i * 2.46;
    s.addShape(pres.shapes.OVAL, { x, y: 1.9, w: 0.6, h: 0.6, fill: { color: C.accent1 }, line: { type: "none" }, objectName: `step-${i + 1}` });
    T(s, String(i + 1), { x, y: 1.9, w: 0.6, h: 0.6, fontSize: 18, bold: true, color: C.background1, align: "center", valign: "middle" });
    if (i < steps.length - 1) s.addShape(pres.shapes.LINE, { x: x + 0.75, y: 2.2, w: 1.55, h: 0, line: { color: C.accent1, width: 1.5, endArrowType: "triangle" }, objectName: `step-line-${i + 1}` });
    T(s, head, { x, y: 2.8, w: 2.2, h: 0.45, fontSize: 18, bold: true });
    T(s, desc, { x, y: 3.3, w: 2.2, h: 2.2, fontSize: 14, color: C.text2 });
  });
  card(s, 0.6, 5.65, 12.1, 0.85);
  T(s, [{ text: "Run it yourself:  ", options: { bold: true } }, { text: "./scripts/podman-lab.sh", options: { fontFace: "IBM Plex Mono" } }, { text: "  with VAULT_LICENSE set, then open http://127.0.0.1:8080" }],
    { x: 0.9, y: 5.65, w: 11.6, h: 0.85, fontSize: 14, valign: "middle" });
  s.addNotes("Before the meeting: export VAULT_LICENSE, run ./scripts/podman-lab.sh and open the UI. Make sure nothing else listens on port 8200. To revoke: vault lease revoke -namespace=demo database/creds/demo-app/<lease-id>. For the least-privilege moment, log in with a token that has only icp-metadata-reader and try to read kv/data/icp-brasil.");

  // ---------- 11. Section: Enterprise ----------
  pres.addSection({ title: "Vault Enterprise in production" });
  s = pres.addSlide({ masterName: "Section", sectionTitle: "Vault Enterprise in production" });
  s.addText("04", { placeholder: "body" });
  s.addText("Vault Enterprise in production", { placeholder: "title" });

  // ---------- 12. Namespaces, used in the demo ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Vault Enterprise in production" });
  s.addText("Namespaces: an Enterprise feature the demo needs", { placeholder: "title" });
  card(s, 0.6, 1.7, 5.6, 4.8, C.text1);
  T(s, "vault namespace demo", { x: 0.95, y: 2.0, w: 5, h: 0.4, fontSize: 14, fontFace: "IBM Plex Mono", color: C.background2 });
  const ns = [["pki_root, pki_int", "Service PKI"], ["kv/icp-brasil", "ICP-Brasil A1"], ["database", "Dynamic PostgreSQL"], ["auth/approle, auth/kubernetes", "Workload identity"], ["policies", "demo-app, icp-metadata-reader"]];
  ns.forEach(([mount, what], i) => {
    const y = 2.6 + i * 0.72;
    s.addShape(pres.shapes.RECTANGLE, { x: 0.95, y, w: 4.9, h: 0.6, fill: { color: C.text2 }, line: { type: "none" }, objectName: `ns-${i}` });
    T(s, mount, { x: 1.15, y, w: 3.3, h: 0.6, fontSize: 12, fontFace: "IBM Plex Mono", color: C.background1, valign: "middle" });
    T(s, what, { x: 4.5, y, w: 1.3, h: 0.6, fontSize: 12, color: C.background2, valign: "middle" });
  });
  const nsBenefits = [
    ["user--multiple", "A Vault per team, on one platform", "Each business unit, product or customer gets its own mounts, policies, auth methods and administrators."],
    ["partnership", "Delegated administration", "Teams run their own namespace. The platform team keeps the root and the guardrails."],
    ["data--center", "Lower operating cost", "One cluster to patch, back up and replicate instead of one cluster per team."],
  ];
  for (const [i, [ic, head, desc]] of nsBenefits.entries()) {
    const y = 1.75 + i * 1.6;
    await tile(s, 6.7, y, ic, 0.6);
    T(s, head, { x: 7.5, y: y - 0.02, w: 5.2, h: 0.4, fontSize: 18, bold: true });
    T(s, desc, { x: 7.5, y: y + 0.42, w: 5.0, h: 0.95, fontSize: 14, color: C.text2 });
  }
  s.addNotes("This is why the lab needs a Vault Enterprise license: Terraform creates the namespace demo and configures everything inside it. Tear down the namespace and the whole lab goes with it. In production, one namespace per business unit or tenant.");

  // ---------- 13. Problems -> capabilities ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Vault Enterprise in production" });
  s.addText("Production problems Vault Enterprise solves", { placeholder: "title" });
  T(s, "When you need to…", { x: 0.6, y: 1.55, w: 5, h: 0.35, fontSize: 12, bold: true, color: C.text2 });
  T(s, "Vault Enterprise provides", { x: 6.85, y: 1.55, w: 5, h: 0.35, fontSize: 12, bold: true, color: C.text2 });
  const caps = [
    ["branch", "Keep secrets available when a region or data center fails", "Disaster recovery and performance replication", "across clusters and clouds"],
    ["hardware-security-module", "Protect keys with validated hardware for regulators", "HSM auto-unseal, Seal Wrap and FIPS 140-3 builds", ""],
    ["task", "Require a second approver before the A1 key is read", "Control groups", "multi-party authorization per request"],
    ["rule", "Enforce security rules as code, not by convention", "Sentinel policies", "for example, maximum certificate TTL or business hours"],
    ["cloud-services", "Serve applications that read cloud secret stores", "Secrets sync", "to AWS, Azure, Google Cloud and GitHub"],
    ["certificate", "Enroll certificates for devices and network gear", "PKI EST and CMPv2", "alongside ACME"],
  ];
  for (const [i, [ic, need, cap, detail]] of caps.entries()) {
    const y = 1.95 + i * 0.78;
    if (i % 2 === 0) s.addShape(pres.shapes.RECTANGLE, { x: 0.6, y, w: 12.1, h: 0.72, fill: { color: C.background2 }, line: { type: "none" }, objectName: `cap-row-${i}` });
    T(s, need, { x: 0.8, y, w: 5.6, h: 0.72, fontSize: 14, valign: "middle" });
    await tile(s, 6.2, y + 0.11, ic, 0.5);
    T(s, [{ text: cap, options: { bold: true } }, ...(detail ? [{ text: "  " + detail, options: { color: C.text2 } }] : [])], { x: 6.85, y, w: 5.75, h: 0.72, fontSize: 14, valign: "middle" });
  }
  s.addNotes("Pick the two or three rows that match what the customer told you on slide 4. Other Enterprise features worth mentioning if asked: performance standby nodes for read scaling, automated integrated-storage snapshots, autopilot upgrades, lease count quotas, and 24x7 support. Check the current feature matrix for the customer's license tier.");

  // ---------- 14. Business value ----------
  pres.addSection({ title: "Business value" });
  s = pres.addSlide({ masterName: "Content gray", sectionTitle: "Business value" });
  s.addText("What changes for the business", { placeholder: "title" });
  const values = [
    ["Minutes", "not weeks", "to issue a certificate. Teams request it through the API, so no tickets."],
    ["Zero", "standing passwords", "for applications. Database users exist only for the length of a lease."],
    ["One", "audit trail", "for every secret read, certificate issued and login, across every runtime."],
    ["One", "platform", "for Podman, Nomad, Kubernetes and AWS, configured with the same Terraform."],
  ];
  values.forEach(([big, unit, desc], i) => {
    const x = 0.6 + i * 3.08;
    card(s, x, 1.7, 2.85, 3.5, C.background1);
    T(s, big, { x: x + 0.3, y: 1.95, w: 2.4, h: 0.95, fontSize: 48, color: C.accent1, fontFace: "IBM Plex Sans Light", valign: "bottom" });
    T(s, unit, { x: x + 0.3, y: 2.95, w: 2.4, h: 0.4, fontSize: 18, bold: true });
    T(s, desc, { x: x + 0.3, y: 3.45, w: 2.35, h: 1.6, fontSize: 14, color: C.text2 });
  });
  T(s, "Less risk from leaked credentials, fewer outages from expired certificates, and less manual work for security and platform teams.", { x: 0.6, y: 5.55, w: 11.8, h: 0.8, fontSize: 18 });
  s.addNotes("Tie each number back to the demo: the certificate card, the database card, Terraform, and the four runtimes. If the customer has incident history with expired certificates or leaked passwords, quantify it here with their numbers.");

  // ---------- 15. Compliance ----------
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Business value" });
  s.addText("Controls auditors ask for, built in", { placeholder: "title" });
  const comp = [
    ["scales", "LGPD", ["Least-privilege policies on every path", "Audit devices log each request", "Short-lived credentials reduce exposure"]],
    ["identification", "ICP-Brasil A1 custody", ["The holder is responsible for the A1 private key", "One versioned copy, not files on shared drives", "Control groups add a second approver"]],
    ["security", "Auditors and regulators", ["Policies and engines reviewed as Terraform code", "HSM and FIPS 140-3 options for key protection", "Replication for continuity requirements"]],
  ];
  for (const [i, [ic, head, bullets]] of comp.entries()) {
    const x = 0.6 + i * 4.1;
    await tile(s, x, 1.75, ic);
    T(s, head, { x, y: 2.65, w: 3.7, h: 0.45, fontSize: 20, bold: true });
    T(s, bullets.map((b, j) => ({ text: b, options: { bullet: true, breakLine: j < bullets.length - 1, paraSpaceAfter: 8 } })), { x, y: 3.2, w: 3.7, h: 2.3, fontSize: 14, color: C.text2 });
  }
  card(s, 0.6, 5.7, 12.1, 0.8);
  T(s, "Vault does not make an organization compliant by itself. It supplies technical controls, with evidence, that compliance programs need.", { x: 0.9, y: 5.7, w: 11.6, h: 0.8, fontSize: 14, valign: "middle" });
  s.addNotes("Keep this factual. LGPD article 46 asks for technical and administrative security measures; Vault supplies controls and evidence. For ICP-Brasil, A1 keys are software keys under the holder's custody; A3 keys live on tokens or HSMs and are not exported into Vault. For banks, map to Resolução CMN 4.893 only with the customer's compliance team.");

  // ---------- 16. Proof of value ----------
  pres.addSection({ title: "Next steps" });
  s = pres.addSlide({ masterName: "Content", sectionTitle: "Next steps" });
  s.addText("Next step: a four-week proof of value", { placeholder: "title" });
  const pov = [
    ["Week 1", "Discover", ["Pick one application and one database", "Agree success criteria and owners", "Issue a Vault Enterprise trial license"]],
    ["Weeks 2–3", "Build", ["Run this lab in your environment", "Move the real A1 certificate into KV", "Dynamic credentials for the chosen database"]],
    ["Week 4", "Decide", ["Results against the success criteria", "Production architecture and sizing", "Business case and commercial proposal"]],
  ];
  pov.forEach(([when, head, bullets], i) => {
    const x = 0.6 + i * 4.1;
    s.addShape(pres.shapes.RECTANGLE, { x, y: 1.7, w: 3.8, h: 0.75, fill: { color: i === 2 ? C.accent2 : C.accent1 }, line: { type: "none" }, objectName: `pov-${i}` });
    T(s, [{ text: when + "  ", options: { fontFace: "IBM Plex Mono", fontSize: 14 } }, { text: head, options: { bold: true, fontSize: 20 } }], { x: x + 0.3, y: 1.7, w: 3.4, h: 0.75, color: C.background1, valign: "middle" });
    card(s, x, 2.45, 3.8, 2.6);
    T(s, bullets.map((b, j) => ({ text: b, options: { bullet: true, breakLine: j < bullets.length - 1, paraSpaceAfter: 8 } })), { x: x + 0.3, y: 2.75, w: 3.3, h: 2.1, fontSize: 14 });
  });
  T(s, "Example success criteria", { x: 0.6, y: 5.35, w: 6, h: 0.35, fontSize: 14, bold: true });
  T(s, "No static database password in the pilot application  ·  Certificates renewed with no human step  ·  Every secret read visible in the audit log", { x: 0.6, y: 5.75, w: 12.1, h: 0.7, fontSize: 14, color: C.text2 });
  s.addNotes("Close on a concrete ask: a date for the discovery workshop and a named owner on the customer side. The repository is the starting point for the proof of value.");

  // ---------- 17. Closing ----------
  s = pres.addSlide({ masterName: "Title", sectionTitle: "Next steps" });
  s.addText("Thank you", { placeholder: "title" });
  s.addText("Questions and discussion", { placeholder: "body" });
  s.addNotes("Leave the demo UI open on another screen for follow-up questions.");

  if (collect) return strings;
  if (strings.size) {
    throw new Error(`i18n/${lang}.json has no translation for:\n` + [...strings].map((x) => "  " + JSON.stringify(x)).join("\n"));
  }
  const out = path.join(__dirname, LANGS[lang].file);
  await pres.writeFile({ fileName: out });
  await applyTheme(out);
  console.log("wrote", path.relative(ROOT, out));
}

async function main() {
  const args = process.argv.slice(2);
  if (args[0] === "--collect") {
    const lang = args[1] || "pt-BR";
    const file = path.join(__dirname, "i18n", lang + ".json");
    const dict = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, "utf8")) : {};
    const todo = [...(await build("en", true))].filter((x) => !(x in dict));
    console.log(JSON.stringify(Object.fromEntries(todo.map((x) => [x, ""])), null, 2));
    return;
  }
  const langs = args.length ? args : Object.keys(LANGS);
  for (const lang of langs) {
    if (!LANGS[lang]) throw new Error(`Unknown language ${lang}. Use one of: ${Object.keys(LANGS).join(", ")}`);
    await build(lang, false);
  }
}

main().catch((e) => { console.error(e.message || e); process.exit(1); });
