#!/usr/bin/env node
// Usage: QUINT_REPORT=FOLDER node report.mjs
// Writes FOLDER/index.html, an HTML report of the Quint specs in this
// folder: what each spec models, from its doc comments and the definitions
// that `quint parse` and `quint docs` find, with its source, and the results
// of the last run of each check. check.sh, generate-traces.sh and
// verify-replay.sh keep those results in FOLDER when QUINT_REPORT names it,
// so run them first with the same QUINT_REPORT. A relative FOLDER is relative
// to the working directory. The README of this folder gives the overview and
// the guide. Needs `quint` on PATH, and no packages.
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
if (!process.env.QUINT_REPORT) {
  process.stderr.write("Usage: QUINT_REPORT=FOLDER node report.mjs\n");
  process.exit(2);
}
const REPORT = resolve(process.env.QUINT_REPORT);
// The README sections that the page puts after the specs. The other sections
// come before the specs, in the order of the README.
const AFTER_SPECS = ["Run the checks", "What the specs do not cover", "Update procedure"];
// The command that runs the live test task of the project. Set it to the
// command of this project, such as `sbt quintLiveTest` or `just quint-live-test`.
const LIVE_TEST_COMMAND = "quintLiveTest";
// The README's diagram. The page works without it: the diagram source shows.
const MERMAID = {
  src: "https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js",
  integrity: "sha384-z0cuOi4jvuyyFKlaE/uufTDT1IuX+FasUgwIYWcQpTQbzihEruzZs4waB7YMxREO",
};

// ------------------------------------------------------------ helpers

function run(command, args, input) {
  const result = spawnSync(command, args, { cwd: HERE, encoding: "utf8", input, maxBuffer: 256 << 20 });
  if (result.error) throw result.error;
  return result;
}

function must(command, args) {
  const result = run(command, args);
  if (result.status !== 0) {
    process.stderr.write(result.stdout + result.stderr);
    throw new Error(`${command} ${args.join(" ")} failed`);
  }
  return result.stdout;
}

const esc = (s) =>
  String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

const slug = (s) =>
  String(s)
    .toLowerCase()
    .replace(/[^a-z0-9 _-]/g, "")
    .trim()
    .replace(/\s+/g, "-");

const fileId = (file) => file.replace(/[^A-Za-z0-9]/g, "-");
const lineLink = (file, line) => `#src-${fileId(file)}-L${line}`;

// A link in the README, made to work from the folder of the report.
function linkTarget(url) {
  if (url.startsWith("#")) return `#guide-${url.slice(1)}`;
  if (/^[a-z]+:/.test(url)) return url;
  return `${relative(REPORT, HERE)}/${url}`;
}

// Markdown inside one line: code, bold and links. The text of a link can hold
// code, as in [`Bank.qnt`](Bank.qnt). Link syntax inside code stays code: the
// scan takes code and links from left to right, so code that starts first
// keeps its brackets.
function inline(text) {
  const s = String(text);
  const plain = (t) => esc(t).replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
  let out = "";
  let last = 0;
  for (const m of s.matchAll(/`([^`]+)`|\[((?:`[^`]+`|[^\]`])+)\]\(([^)\s]+)\)/g)) {
    out += plain(s.slice(last, m.index));
    out += m[1] !== undefined ? `<code>${esc(m[1])}</code>` : `<a href="${esc(linkTarget(m[3]))}">${inline(m[2])}</a>`;
    last = m.index + m[0].length;
  }
  return out + plain(s.slice(last));
}

function table(head, rows, cls = "") {
  const th = head.map((h) => `<th>${h}</th>`).join("");
  const body = rows.map((r) => `<tr>${r.map((c) => `<td>${c}</td>`).join("")}</tr>`).join("\n");
  return `<table class="${cls}"><thead><tr>${th}</tr></thead><tbody>\n${body}\n</tbody></table>`;
}

// The Markdown of the README and of doc comments: headings, paragraphs,
// lists of one level, tables and fenced code.
function markdown(md, offset = 0) {
  const lines = md.split("\n");
  const out = [];
  const blockStart = (l) => /^(#{1,6}\s|```|\||\s*([-*]|\d+\.)\s)/.test(l);
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    let m;
    if (!line.trim()) {
      i++;
    } else if ((m = line.match(/^```(\w*)/))) {
      const body = [];
      for (i++; i < lines.length && !lines[i].startsWith("```"); i++) body.push(lines[i]);
      i++;
      out.push(
        m[1] === "mermaid"
          ? `<pre class="mermaid">${esc(body.join("\n"))}</pre>`
          : `<pre><code>${esc(body.join("\n"))}</code></pre>`,
      );
    } else if ((m = line.match(/^(#{1,6})\s+(.*)$/))) {
      const level = Math.min(6, m[1].length + offset);
      out.push(`<h${level} id="guide-${slug(m[2])}">${inline(m[2])}</h${level}>`);
      i++;
    } else if (line.startsWith("|")) {
      const rows = [];
      while (i < lines.length && lines[i].startsWith("|")) rows.push(lines[i++]);
      const cells = (r) =>
        r
          .trim()
          .replace(/^\||\|$/g, "")
          .split(/(?<!\\)\|/)
          .map((c) => inline(c.trim().replace(/\\\|/g, "|")));
      out.push(table(cells(rows[0]), rows.slice(2).map(cells)));
    } else if ((m = line.match(/^(\s*)([-*]|\d+\.)\s+/))) {
      const indent = m[1].length;
      const items = [];
      while (i < lines.length) {
        const item = lines[i].match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
        if (item && item[1].length === indent) items.push(item[3]);
        else if (lines[i].trim() && /^\s+/.test(lines[i]) && items.length) items[items.length - 1] += ` ${lines[i].trim()}`;
        else break;
        i++;
      }
      const tag = /\d/.test(m[2]) ? "ol" : "ul";
      out.push(`<${tag}>${items.map((t) => `<li>${inline(t)}</li>`).join("")}</${tag}>`);
    } else {
      const para = [lines[i++].trim()];
      while (i < lines.length && lines[i].trim() && !blockStart(lines[i])) para.push(lines[i++].trim());
      out.push(`<p>${inline(para.join(" "))}</p>`);
    }
  }
  return out.join("\n");
}

// The README split at its level-2 headings: its title, its introduction,
// and each section by its heading.
function readme() {
  const path = join(HERE, "README.md");
  const text = existsSync(path) ? readFileSync(path, "utf8") : "";
  const [head, ...rest] = text.split(/^## /m);
  const title = (head.match(/^# (.*)$/m) || [, "Quint specs"])[1];
  const intro = head.replace(/^# .*$/m, "");
  const sections = rest.map((s) => {
    const nl = s.indexOf("\n");
    return { title: s.slice(0, nl).trim(), body: s.slice(nl + 1) };
  });
  return { title, intro, sections };
}

// ------------------------------------------------------------ results

// The files that the checks kept, of one kind: the arguments of the header
// line `# KIND ARG...`, and the output of the Quint run below it.
function kept(kind) {
  if (!existsSync(REPORT)) return [];
  return readdirSync(REPORT)
    .filter((f) => f.startsWith(`${kind}.`) && f.endsWith(".txt"))
    .sort()
    .map((f) => {
      const text = readFileSync(join(REPORT, f), "utf8");
      const nl = text.indexOf("\n");
      const args = text.slice(0, nl).split(" ").slice(2);
      return { file: args[0], module: args[1], args, body: text.slice(nl + 1) };
    });
}

function observed(body) {
  const counts = new Map();
  for (const m of body.matchAll(/^(\S+) was observed in (\d+) trace\(s\) out of (\d+) explored \(([\d.]+)%\)/gm)) {
    counts.set(m[1], { count: Number(m[2]), total: Number(m[3]), percent: m[4] });
  }
  return counts;
}

const checkedInvariants = (body) => ((body.match(/^Checked invariants: (.*)$/m) || [, ""])[1] || "").split(/,\s*/).filter(Boolean);

function missLine(counts, samples, traces) {
  const input = [...counts].map(([name, c]) => `${name} ${c.count}`).join("\n");
  const result = run("bash", ["miss-chance.sh", String(samples), String(traces)], `${input}\n`);
  return { line: result.stdout.trim(), ok: result.status === 0 };
}

function lines(file) {
  const path = join(REPORT, file);
  return existsSync(path) ? readFileSync(path, "utf8").split("\n").filter(Boolean) : [];
}

const results = {
  tests: kept("test"),
  simulations: kept("simulate"),
  counterexamples: kept("counterexample"),
  corpora: kept("generate"),
  scenarios: kept("scenarios"),
  rates: kept("rates"),
  expected: lines("expected.txt"),
  replayed: new Set(lines("replayed.txt")),
  live: lines("live-runs.tsv").map((l) => l.split("\t")),
  // The failure message of the last run of each script, or "" when it passed.
  checkFailure: lines("check-failure.txt").join(" "),
  generateFailure: lines("generate-failure.txt").join(" "),
};

// check.sh ends the header line of each kept file with the status of the
// run: ok or failed.
const ok = (r) => r.args.at(-1) === "ok";
// check.sh deletes every kept file at its start, and stops at its first
// failure. So a check of check.sh with no kept result did not run when
// check.sh failed, or when check.sh kept no result at all.
const checkKept = results.tests.length + results.simulations.length + results.counterexamples.length > 0;
const notRun = (list) => list.length === 0 && (results.checkFailure !== "" || !checkKept);
// verify-replay.sh keeps expected.txt at its start, and generate-traces.sh
// deletes it. So the replay of the current traces ran when the file exists.
const replayRan = results.expected.length > 0;
// The text after a failed result of a script: the failure stopped the script
// there.
const stoppedHere = (script, message) => (message ? ` <code>${script}</code> stopped here: ${esc(message)}` : "");
// The result of the rate run of a replay instance.
const rateRun = (rate) => ` Rate run: ${badge(rate.args[3] === "ok", "meets the miss chance", "over the miss chance")} ${esc(rate.body.trim())}.`;
// The text before the summary when a script failed. Each script stops at its
// first failure.
const failure = (script, message) =>
  message ? `<p>${badge(false)} <code>${script}</code> failed, so the checks after its failure did not run. The failure: ${esc(message)}</p>` : "";

function testResults(body) {
  const out = new Map();
  for (const m of body.matchAll(/^\s+ok (\S+) passed/gm)) out.set(m[1], "passed");
  for (const m of body.matchAll(/^\s+\d+\) (\S+) failed/gm)) out.set(m[1], "failed");
  return out;
}

// The scenario that covers each observation: OBSERVATION=FOLDER/TEST.
function mappings(corpus) {
  return corpus.args
    .slice(6)
    .filter((a) => a.includes("="))
    .map((a) => {
      const [name, scenario] = a.split("=");
      return { name, folder: scenario.split("/")[0], test: scenario.split("/").slice(1).join("/") };
    });
}

// ------------------------------------------------------------ the specs

// What `quint parse` and `quint docs` find in a file: its modules and their
// definitions, each with its kind, doc comment, signature and lines.
function model(file) {
  const tmp = mkdtempSync(join(tmpdir(), "quint-report-"));
  try {
    must("quint", ["parse", file, "--out", join(tmp, "ir.json"), "--source-map", join(tmp, "map.json")]);
    const ir = JSON.parse(readFileSync(join(tmp, "ir.json"), "utf8"));
    const sourceMap = JSON.parse(readFileSync(join(tmp, "map.json"), "utf8"));
    const signatures = {};
    let module = null;
    let name = null;
    for (const line of must("quint", ["docs", file]).split("\n")) {
      let m;
      if ((m = line.match(/^# Documentation for (\S+)/))) signatures[(module = m[1])] = {};
      else if ((m = line.match(/^## (\S+)$/))) name = m[1];
      else if ((m = line.match(/^Signature: `(.*)`$/)) && module && name) signatures[module][name] = m[1];
    }
    const source = readFileSync(join(HERE, file), "utf8");
    const ownFile = Object.entries(sourceMap.sourceIndex).find(([, p]) => p.endsWith(`/${file}`))?.[0];
    const at = (id) => sourceMap.map[id];
    const range = (id) => {
      const loc = at(id);
      return loc ? { start: loc[1].line + 1, end: loc[2].line + 1, from: loc[1].index, to: loc[2].index + 1 } : null;
    };
    const modules = ir.modules
      .filter((m) => String(at(m.id)?.[0]) === ownFile)
      .sort((a, b) => (at(a.id)?.[1].index ?? 0) - (at(b.id)?.[1].index ?? 0))
      .map((m) => {
        // A definition's own range covers its name; its extent covers its
        // type and its body too.
        const extent = (d) => {
          const parts = [d.id, d.expr?.id, d.type?.id, d.typeAnnotation?.id].map((id) => id !== undefined && range(id)).filter(Boolean);
          return parts.length ? { from: Math.min(...parts.map((r) => r.from)), to: Math.max(...parts.map((r) => r.to)) } : null;
        };
        const decls = m.declarations.map((d) => ({ ...d, range: range(d.id), extent: extent(d), body: d.expr && range(d.expr.id), signature: signatures[m.name]?.[d.name] }));
        const types = decls.filter((d) => d.kind === "typedef" && d.extent);
        // The constructors of a sum type are definitions inside its type.
        const ofType = (d) => d.range && types.some((t) => t !== d && t.extent.from <= d.range.from && d.range.to <= t.extent.to);
        return {
          name: m.name,
          range: range(m.id),
          doc: moduleDoc(source, m.name),
          decls: decls.filter((d) => !ofType(d)),
          text: (d) => (d.extent ? source.slice(d.extent.from, d.extent.to) : ""),
          body: (d) => (d.body ? source.slice(d.body.from, d.body.to) : ""),
        };
      });
    return { file, source, modules };
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

// The /** ... */ comment just before `module NAME`, as Markdown.
function moduleDoc(source, name) {
  const all = source.split("\n");
  const at = all.findIndex((l) => new RegExp(`^\\s*module\\s+${name}\\b`).test(l));
  let end = at - 1;
  while (end >= 0 && !all[end].trim()) end--;
  if (end < 0 || !all[end].trim().endsWith("*/")) return "";
  let start = end;
  while (start >= 0 && !all[start].trim().startsWith("/**")) start--;
  if (start < 0) return "";
  return all
    .slice(start, end + 1)
    .map((l) => l.replace(/^\s*\/\*\*\s?/, "").replace(/\s*\*\/\s*$/, "").replace(/^\s*\*\s?/, ""))
    .join("\n");
}

const nameCell = (file, d) => (d.range ? `<a href="${lineLink(file, d.range.start)}"><code>${esc(d.name)}</code></a>` : `<code>${esc(d.name)}</code>`);
const docCell = (d) => (d.doc ? inline(d.doc.replace(/\s*\n\s*/g, " ")) : "");
// The doc comment, or else a short definition: `bool = events.contains(Rotated)`.
const docOrBody = (m, d) => {
  if (d.doc) return docCell(d);
  const body = m.body(d).replace(/\s+/g, " ").trim();
  return body && body.length <= 160 ? `<code>${esc(body)}</code>` : "";
};
// The type in a signature such as `var used: List[int]`.
const typeOf = (d) => (d.signature || "").replace(/^(const|var)\s+\S+:\s*/, "").replace(/^type\s+\S+\s*=\s*/, "");
const params = (d) => {
  const m = (d.signature || "").match(/^action \S+: (\(.*\)) => bool$/);
  return m ? m[1] : "";
};
const percent = (c) => (c ? `${c.percent}%` : "–");
const badge = (ok, yes = "passed", no = "failed") => `<span class="badge ${ok ? "ok" : "bad"}">${ok ? yes : no}</span>`;

const groups = [
  ["Constants", (d) => d.kind === "const", (f, d) => [nameCell(f, d), `<code>${esc(typeOf(d))}</code>`, docCell(d)], ["Constant", "Type", "What it is"]],
  ["Types", (d) => d.kind === "typedef", (f, d) => [nameCell(f, d), `<code>${esc(typeOf(d))}</code>`, docCell(d)], ["Type", "Definition", "What it is"]],
  ["State variables", (d) => d.kind === "var", (f, d) => [nameCell(f, d), `<code>${esc(typeOf(d))}</code>`, docCell(d)], ["Variable", "Type", "What it holds"]],
  ["Actions", (d) => d.qualifier === "action", (f, d) => [nameCell(f, d), `<code>${esc(params(d))}</code>`, docCell(d)], ["Action", "Arguments", "What it does"]],
  ["Temporal properties", (d) => d.qualifier === "temporal", (f, d) => [nameCell(f, d), docCell(d)], ["Property", "What it states"]],
];

function specSection(spec, test) {
  const file = spec.file;
  const decls = spec.modules.flatMap((m) => m.decls);
  const invariants = decls.filter((d) => d.qualifier === "invariant");
  const observations = decls.filter((d) => d.qualifier === "observation");
  const actions = decls.filter((d) => d.qualifier === "action");
  const sims = results.simulations.filter((r) => r.file === file);
  const corpora = results.corpora.filter((r) => r.file === file);
  const counters = results.counterexamples.filter((r) => r.file === file);
  const tests = test ? test.modules.flatMap((m) => m.decls.filter((d) => d.qualifier === "run").map((d) => ({ ...d, module: m.name }))) : [];
  const out = [];
  out.push(`<section id="spec-${fileId(file)}" class="spec">`);
  out.push(`<h2><code>${esc(file)}</code></h2>`);
  out.push(
    `<p class="facts">${spec.modules.length} modules · ${invariants.length} invariants · ${observations.length} observations · ${actions.length} actions · ${tests.length} scenario tests</p>`,
  );

  // The tables of invariants and observations. Each row holds a definition d
  // and the module m that declares it. A definition of an instance module
  // has a note that names the instance.
  const isInstance = (m) => m.decls.some((d) => d.kind === "instance");
  const nameWithModule = (m, d) => `${nameCell(file, d)}${isInstance(m) ? `<br><span class="note">in <code>${esc(m.name)}</code></span>` : ""}`;
  // Whether the run r counts for a definition of module m: each instance has
  // the definitions of a base module, but a definition of an instance module
  // belongs to the runs of that module only.
  const counts = (m, r) => !isInstance(m) || r.module === m.name;
  const invariantTable = (rows) =>
    table(
      ["Invariant", "What it states", "Holds in", "Broken, as expected, in"],
      rows.map(({ m, d }) => [
        nameWithModule(m, d),
        docCell(d),
        [...sims.filter(ok), ...corpora].filter((r) => counts(m, r) && checkedInvariants(r.body).includes(d.name)).map((r) => `<code>${esc(r.module)}</code>`).join(", "),
        counters.filter((r) => counts(m, r) && ok(r) && r.args[2] === d.name).map((r) => `<code>${esc(r.module)}</code>`).join(", "),
      ]),
    );
  const observationTable = (rows) =>
    table(
      ["Observation", "What it shows", ...sims.map((r) => `Simulation<br><code>${esc(r.module)}</code>`), ...corpora.map((r) => `Replay<br><code>${esc(r.module)}</code>`), "Scenario"],
      rows.map(({ m, d }) => [
        nameWithModule(m, d),
        docOrBody(m, d),
        ...sims.map((r) => (counts(m, r) ? percent(observed(r.body).get(d.name)) : "–")),
        ...corpora.map((r) => (counts(m, r) ? percent(observed(r.body).get(d.name)) : "–")),
        corpora.filter((r) => counts(m, r)).flatMap((r) => mappings(r).filter((x) => x.name === d.name)).map((x) => `<code>${esc(x.test)}</code>`).join(", "),
      ]),
      "numbers",
    );
  const declared = (modules, qualifier) => modules.flatMap((m) => m.decls.filter((d) => d.qualifier === qualifier).map((d) => ({ m, d })));

  // What it models: the doc comment of each module.
  for (const m of spec.modules) {
    const instance = m.decls.find((d) => d.kind === "instance");
    if (instance) continue;
    out.push(`<h3 id="mod-${fileId(file)}-${esc(m.name)}">Module <code>${esc(m.name)}</code></h3>`);
    if (m.doc) out.push(`<div class="doc">${markdown(m.doc)}</div>`);
    const imports = m.decls.filter((d) => d.kind === "import");
    if (imports.length) out.push(`<p class="facts">Imports: ${imports.map((d) => `<code>${esc(m.text(d) || d.protoName)}</code>`).join(", ")}</p>`);
    for (const [title, select, row, head] of groups) {
      const rows = m.decls.filter(select);
      if (rows.length) out.push(`<h4>${title}</h4>`, table(head, rows.map((d) => row(file, d))));
    }
    const invs = declared([m], "invariant");
    if (invs.length) out.push("<h4>Invariants</h4>", invariantTable(invs));
    const obs = declared([m], "observation");
    if (obs.length) {
      out.push("<h4>Observations</h4>");
      out.push(
        `<p class="note">The share of traces that reach each observation: in the simulation of the small instance, and in the random traces that the replay reads. A scenario covers an observation that the random traces cannot reach.</p>`,
      );
      out.push(observationTable(obs));
    }
    const others = m.decls.filter((d) => d.kind === "def" && ["val", "def", "puredef", "pureval"].includes(d.qualifier));
    if (others.length) {
      out.push(`<details><summary>Other definitions (${others.length})</summary>`);
      out.push(table(["Definition", "Signature", "What it is"], others.map((d) => [nameCell(file, d), `<code>${esc(d.signature || "")}</code>`, docCell(d)])));
      out.push("</details>");
    }
  }

  // The instances, and what each one is for.
  const instances = spec.modules.filter((m) => m.decls.some((d) => d.kind === "instance"));
  if (instances.length) {
    out.push("<h3>Instances</h3>");
    out.push(
      table(
        ["Instance", "Constants", "Used for"],
        instances.map((m) => {
          const d = m.decls.find((x) => x.kind === "instance");
          // Each kept counterexample names one invariant.
          const counter = counters.filter((r) => r.module === m.name);
          const breaks = (list, verb) => (list.length ? [`counterexample: ${verb} ${list.map((r) => r.args[2]).join(", ")}`] : []);
          const uses = [
            ...sims.filter((r) => r.module === m.name).map((r) => `simulation: ${r.args[2]} traces of ${r.args[3]} steps`),
            ...corpora.filter((r) => r.module === m.name).map((r) => `replay: ${r.args[3]} random traces of ${r.args[4]} steps`),
            ...breaks(counter.filter(ok), "breaks"),
            ...breaks(counter.filter((r) => !ok(r)), "does not break"),
          ];
          return [
            `<a href="${lineLink(file, m.range?.start ?? 1)}"><code>${esc(m.name)}</code></a>${m.doc ? `<div class="doc">${markdown(m.doc)}</div>` : ""}`,
            `<code>${esc(m.text(d))}</code>`,
            uses.length ? uses.map(esc).join("<br>") : "–",
          ];
        }),
      ),
    );
    // The invariants and observations that an instance module declares, such
    // as an observation that only this instance can reach.
    const instanceInvariants = declared(instances, "invariant");
    if (instanceInvariants.length) out.push("<h4>Invariants of the instances</h4>", invariantTable(instanceInvariants));
    const instanceObservations = declared(instances, "observation");
    if (instanceObservations.length) out.push("<h4>Observations of the instances</h4>", observationTable(instanceObservations));
  }

  // The results of the checks of this spec.
  out.push("<h3>Results</h3>");
  const items = [];
  for (const r of sims) {
    const run = `Simulation of <code>${esc(r.module)}</code>: ${esc(r.args[2])} traces of ${esc(r.args[3])} steps from seed ${esc(r.args[4] ?? "?")}`;
    if (!ok(r)) {
      items.push(`<li>${badge(false)} ${run}.${stoppedHere("check.sh", results.checkFailure)}</li>`);
      continue;
    }
    const miss = missLine(observed(r.body), r.args[2], r.args[2]);
    items.push(
      `<li>${badge(true)} ${run}, ${checkedInvariants(r.body).length} invariants held, ${observed(r.body).size} observations reached. Miss chance: ${esc(miss.line)}.</li>`,
    );
  }
  for (const r of counters) {
    items.push(
      ok(r)
        ? `<li>${badge(true, "found")} Counterexample: <code>${esc(r.module)}</code> breaks ${esc(r.args[2])}, as expected.</li>`
        : `<li>${badge(false, "found", "not found")} Counterexample: <code>${esc(r.module)}</code> does not break ${esc(r.args[2])}, but it must.${stoppedHere("check.sh", results.checkFailure)}</li>`,
    );
  }
  for (const r of corpora) {
    const folder = r.args[2];
    const want = results.expected.filter((p) => p.startsWith(`${folder}/`));
    const got = want.filter((p) => results.replayed.has(p));
    const rate = results.rates.find((x) => x.module === r.module);
    const replay = replayRan
      ? `${badge(got.length === want.length && want.length > 0)} Replay of <code>${esc(r.module)}</code>: ${got.length} of ${want.length} random traces in <code>${esc(folder)}</code> replayed on the code.`
      : `Replay of <code>${esc(r.module)}</code>: ${esc(r.args[3])} random traces in <code>${esc(folder)}</code>. The replay did not run.`;
    items.push(`<li>${replay}${rate ? rateRun(rate) : ""}</li>`);
  }
  // generate-traces.sh keeps the rates file of an instance after its rate
  // run, and the generate file only when the instance passes. So a rates file
  // with no generate file is the instance where the script stopped.
  for (const rate of results.rates.filter((x) => x.file === file && !corpora.some((r) => r.module === x.module))) {
    items.push(`<li>${badge(false)} Replay of <code>${esc(rate.module)}</code>.${rateRun(rate)}${stoppedHere("generate-traces.sh", results.generateFailure)}</li>`);
  }
  out.push(`<ul class="results">${items.join("\n")}</ul>`);

  // The scenario tests.
  if (test) {
    const replayedModule = results.scenarios.find((r) => r.file === test.file);
    const folder = replayedModule?.args[2];
    const testResult = new Map(results.tests.filter((r) => r.file === test.file).flatMap((r) => [...testResults(r.body)].map(([n, v]) => [`${r.module}.${n}`, v])));
    // The note that names the module of a test, only when it gives
    // information: the test is not in the replayed module, or no module is
    // replayed and the tests are in more than one module.
    const testModules = new Set(tests.map((d) => d.module));
    const moduleNote = (d) => (replayedModule ? d.module !== replayedModule.module : testModules.size > 1);
    out.push(`<h3>Scenario tests: <code>${esc(test.file)}</code></h3>`);
    for (const m of test.modules) if (m.doc) out.push(`<div class="doc">${markdown(m.doc)}</div>`);
    out.push(
      table(
        ["Test", "What it checks", "Result", "Replayed", "Covers"],
        tests.map((d) => {
          const result = testResult.get(`${d.module}.${d.name}`);
          const replayed = folder && d.module === replayedModule.module && results.replayed.has(`${folder}/${d.name}.itf.json`);
          const covers = corpora.flatMap((r) => mappings(r).filter((x) => x.folder === folder && x.test === d.name)).map((x) => `<code>${esc(x.name)}</code>`);
          return [
            `${nameCell(test.file, d)}${moduleNote(d) ? `<br><span class="note">in <code>${esc(d.module)}</code></span>` : ""}`,
            docCell(d),
            result ? badge(result === "passed") : "–",
            replayed ? "yes" : "no",
            covers.join(", "),
          ];
        }),
      ),
    );
  }

  out.push(sourceListing(spec));
  if (test) out.push(sourceListing(test));
  out.push("</section>");
  return out.join("\n");
}

// The source of a file, with an anchor on each line and the comments and
// keywords marked.
function sourceListing(spec) {
  const id = fileId(spec.file);
  let inBlock = false;
  const keywords = /\b(module|import|from|export|const|var|type|val|def|pure|action|run|invariant|observation|temporal|nondet|all|any|and|or|not|if|else|match|implies|iff)\b/g;
  const code = (s) => esc(s).replace(keywords, '<span class="kw">$1</span>');
  const rows = spec.source.split("\n").map((line, i) => {
    let html;
    if (inBlock || line.trim().startsWith("/*")) {
      inBlock = !line.includes("*/");
      html = `<span class="cm">${esc(line)}</span>`;
    } else {
      const at = line.indexOf("//");
      html = at >= 0 ? `${code(line.slice(0, at))}<span class="cm">${esc(line.slice(at))}</span>` : code(line);
    }
    return `<span class="line" id="src-${id}-L${i + 1}"><span class="ln">${i + 1}</span>${html}</span>`;
  });
  return `<details class="source" id="src-${id}"><summary>Source of <code>${esc(spec.file)}</code> (${rows.length} lines)</summary><pre><code>${rows.join("")}</code></pre></details>`;
}

// ------------------------------------------------------------ the page

const guide = readme();
const specFiles = readdirSync(HERE)
  .filter((f) => f.endsWith(".qnt") && !f.endsWith("_test.qnt"))
  .sort();
const specs = specFiles.map((f) => ({ spec: model(f), test: existsSync(join(HERE, f.replace(/\.qnt$/, "_test.qnt"))) ? model(f.replace(/\.qnt$/, "_test.qnt")) : null }));
const quintVersion = must("quint", ["--version"]).trim();
// The settings in settings.sh: each group of NAME=${NAME:-VALUE} lines,
// with the comment above it.
function settings() {
  const path = join(HERE, "settings.sh");
  if (!existsSync(path)) return [];
  const groups = [];
  let doc = [];
  let group = null;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    const m = line.match(/^([A-Z_]+)=\$\{\1:-(.*)\}$/);
    if (m) {
      if (!group) groups.push((group = { doc: doc.join(" "), values: [] }));
      group.values.push({ name: m[1], value: m[2] });
      doc = [];
    } else {
      group = null;
      if (line.startsWith("#") && !line.startsWith("# shellcheck")) doc.push(line.replace(/^#\s?/, ""));
      else doc = [];
    }
  }
  return groups;
}
const settingGroups = settings();
const setting = (name) => process.env[name] || settingGroups.flatMap((g) => g.values).find((v) => v.name === name)?.value;
const missChance = setting("MISS_CHANCE") ?? "?";
// The miss chance as a percentage. toPrecision removes the floating-point
// error of the product: 0.07 * 100 is 7.000000000000001.
const missPercent = Number((Number(missChance) * 100).toPrecision(12));

const allTests = results.tests.flatMap((r) => [...testResults(r.body).values()]);
const randomTraces = results.corpora.reduce((n, r) => n + Number(r.args[3]), 0);
const replayedAll = results.expected.filter((p) => results.replayed.has(p)).length;
const ratesOk = results.rates.filter((r) => r.args[3] === "ok").length;
const liveOk = results.live.filter((r) => r[2] === "passed").length;
const simulationsOk = results.simulations.filter(ok).length;
const simulationRuns = `each ${esc(results.simulations[0]?.args[2] ?? "?")} traces of ${esc(results.simulations[0]?.args[3] ?? "?")} steps`;
const counterexamplesOk = results.counterexamples.filter(ok).length;
// A row of a check that check.sh runs: "not run" when check.sh stopped before it.
const checkRow = (name, list, result, mark) => (notRun(list) ? [name, "not run", ""] : [name, result, mark]);
const summary = table(
  ["Check", "Result", ""],
  [
    checkRow(
      "Scenario tests",
      results.tests,
      `${allTests.filter((t) => t === "passed").length} of ${allTests.length} passed`,
      badge(allTests.length > 0 && allTests.every((t) => t === "passed") && results.tests.every(ok)),
    ),
    checkRow(
      "Simulation",
      results.simulations,
      simulationsOk === results.simulations.length
        ? `${results.simulations.length} instances, ${simulationRuns}, every invariant held, every observation reached often enough`
        : `${simulationsOk} of ${results.simulations.length} instances passed, ${simulationRuns}`,
      badge(results.simulations.length > 0 && simulationsOk === results.simulations.length),
    ),
    checkRow(
      "Counterexamples",
      results.counterexamples,
      counterexamplesOk === results.counterexamples.length
        ? `${results.counterexamples.length} found, as expected`
        : `${counterexamplesOk} of ${results.counterexamples.length} expected violations found`,
      badge(counterexamplesOk === results.counterexamples.length, "found", "not found"),
    ),
    replayRan
      ? ["Replay", `${replayedAll} of ${results.expected.length} traces replayed on the code: ${randomTraces} random and ${results.expected.length - randomTraces} scenario traces`, badge(replayedAll === results.expected.length && replayedAll > 0)]
      : ["Replay", "not run", ""],
    ["Trace counts", results.rates.length ? `${ratesOk} of ${results.rates.length} replay instances have enough random traces for the miss chance` : "not run", results.rates.length ? badge(ratesOk === results.rates.length) : ""],
    ["Live runs", results.live.length ? `${liveOk} of ${results.live.length} recorded runs passed` : "none recorded", results.live.length ? badge(liveOk === results.live.length) : ""],
  ],
);

const front = guide.sections.filter((s) => !AFTER_SPECS.includes(s.title));
const back = guide.sections.filter((s) => AFTER_SPECS.includes(s.title));
const section = (s) => `<section id="guide-${slug(s.title)}">${markdown(`## ${s.title}\n${s.body}`)}</section>`;

const nav = [
  ["#results", "Results"],
  ["#settings", "Settings"],
  ...front.map((s) => [`#guide-${slug(s.title)}`, s.title]),
  ...specs.map(({ spec }) => [`#spec-${fileId(spec.file)}`, spec.file]),
  ["#replay", "Replay"],
  ["#live", "Live runs"],
  ...back.map((s) => [`#guide-${slug(s.title)}`, s.title]),
];

const css = `
:root { --bg: #fff; --fg: #1f2328; --muted: #59636e; --line: #d1d9e0; --code: #f6f8fa; --accent: #0969da; --ok: #1a7f37; --bad: #cf222e; --mark: #fff8c5; }
@media (prefers-color-scheme: dark) { :root { --bg: #0d1117; --fg: #e6edf3; --muted: #9198a1; --line: #3d444d; --code: #151b23; --accent: #4493f8; --ok: #3fb950; --bad: #f85149; --mark: #3b2e00; } }
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--fg); font: 15px/1.55 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; }
.layout { display: grid; grid-template-columns: 240px minmax(0, 1fr); }
nav { position: sticky; top: 0; height: 100vh; overflow: auto; padding: 24px 16px; border-right: 1px solid var(--line); font-size: 14px; }
nav a { display: block; padding: 3px 6px; color: var(--fg); text-decoration: none; border-radius: 4px; }
nav a:hover { background: var(--code); }
main { padding: 24px 40px 80px; max-width: 1200px; }
h1 { font-size: 28px; margin: 0 0 4px; }
h2 { font-size: 22px; margin-top: 48px; padding-bottom: 6px; border-bottom: 1px solid var(--line); }
h3 { font-size: 18px; margin-top: 32px; }
h4 { font-size: 15px; margin: 20px 0 8px; color: var(--muted); text-transform: uppercase; letter-spacing: .04em; }
a { color: var(--accent); }
code { font: 13px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--code); padding: 1px 4px; border-radius: 4px; }
pre { background: var(--code); padding: 12px; border-radius: 6px; overflow: auto; }
pre code { padding: 0; background: none; }
table { border-collapse: collapse; width: 100%; margin: 8px 0 16px; font-size: 14px; }
th, td { border: 1px solid var(--line); padding: 6px 8px; text-align: left; vertical-align: top; }
th { background: var(--code); font-weight: 600; }
table.numbers td:nth-child(n+3):not(:last-child) { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
.facts, .note { color: var(--muted); font-size: 14px; }
.doc { border-left: 3px solid var(--line); padding-left: 12px; margin: 8px 0; }
.doc p { margin: 6px 0; }
.badge { display: inline-block; padding: 0 8px; border-radius: 10px; font-size: 12px; font-weight: 600; color: #fff; white-space: nowrap; }
.badge.ok { background: var(--ok); } .badge.bad { background: var(--bad); }
ul.results li { margin: 6px 0; }
details { margin: 12px 0; }
summary { cursor: pointer; color: var(--accent); }
details.source pre { max-height: 70vh; font-size: 13px; line-height: 1.45; }
.line { display: block; min-height: 1.45em; white-space: pre; }
h2 code, h3 code { font-size: .9em; }
.line:target { background: var(--mark); }
.ln { display: inline-block; width: 3.5em; color: var(--muted); user-select: none; }
.cm { color: var(--muted); }
.kw { color: var(--accent); font-weight: 600; }
pre.mermaid { background: none; text-align: center; }
@media (max-width: 900px) { .layout { display: block; } nav { position: static; height: auto; border-right: 0; border-bottom: 1px solid var(--line); } main { padding: 16px; } }
`;

const script = `
function openTarget() {
  const id = decodeURIComponent(location.hash.slice(1));
  const el = id && document.getElementById(id);
  if (!el) return;
  const box = el.closest("details");
  if (box && !box.open) { box.open = true; el.scrollIntoView({ block: "center" }); }
}
addEventListener("hashchange", openTarget);
addEventListener("DOMContentLoaded", openTarget);
if (window.mermaid) {
  mermaid.initialize({ startOnLoad: true, theme: matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "default" });
}
`;

const made = new Date().toISOString().slice(0, 16).replace("T", " ");
const page = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(guide.title)}: report</title>
<style>${css}</style>
<script src="${MERMAID.src}" integrity="${MERMAID.integrity}" crossorigin="anonymous"></script>
</head>
<body>
<div class="layout">
<nav>${nav.map(([href, text]) => `<a href="${esc(href)}">${esc(text)}</a>`).join("\n")}</nav>
<main>
<h1>${inline(guide.title)}</h1>
<p class="facts">Report made ${esc(made)} UTC with Quint ${esc(quintVersion)}, from the last run of each check. The miss chance is ${esc(missPercent)}%.</p>
${markdown(guide.intro)}
<section id="results"><h2>Results</h2>${failure("check.sh", results.checkFailure)}${failure("generate-traces.sh", results.generateFailure)}${summary}</section>
<section id="settings"><h2>Settings</h2>
<p>From <code>settings.sh</code>. An environment variable of the same name overrides a value for one run.</p>
${table(
  ["Setting", "Value", "What it sets"],
  settingGroups.map((g) => [
    g.values.map((v) => `<code>${esc(v.name)}</code>`).join("<br>"),
    g.values.map((v) => esc(setting(v.name))).join("<br>"),
    inline(g.doc),
  ]),
)}
</section>
${front.map(section).join("\n")}
${specs.map(({ spec, test }) => specSection(spec, test)).join("\n")}
<section id="replay"><h2>Replay</h2>
<p>Each trace folder, the number of traces that the manifest lists, and the number that the replay ran on the code.</p>
${
  replayRan
    ? table(
        ["Trace folder", "Traces", "Replayed"],
        [...new Set(results.expected.map((p) => p.split("/")[0]))].sort().map((f) => {
          const want = results.expected.filter((p) => p.startsWith(`${f}/`));
          const got = want.filter((p) => results.replayed.has(p)).length;
          return [`<code>${esc(f)}</code>`, String(want.length), `${got} ${badge(got === want.length)}`];
        }),
        "numbers",
      )
    : "<p>The replay did not run.</p>"
}
</section>
<section id="live"><h2>Live runs</h2>
${
  results.live.length
    ? table(["Seed", "Time", "Result"], results.live.slice(-20).reverse().map(([seed, time, result]) => [`<code>${esc(seed)}</code>`, esc(time), badge(result === "passed")]))
    : `<p>No live run is recorded. Run <code>${esc(LIVE_TEST_COMMAND)}</code>.</p>`
}
<p class="note">Repeat a run with <code>QUINT_SEED=&lt;seed&gt; ${esc(LIVE_TEST_COMMAND)}</code>.</p>
</section>
${back.map(section).join("\n")}
</main>
</div>
<script>${script}</script>
</body>
</html>
`;
mkdirSync(REPORT, { recursive: true });
writeFileSync(join(REPORT, "index.html"), page);
process.stdout.write(`Wrote ${join(REPORT, "index.html")}\n`);
