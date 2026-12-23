#!/usr/bin/env node
/**
 * Architecture boundary gate for TasUI (C++/Qt + QML).
 *
 * Enforces the lower-triangular DAG layer rules and decoupling invariants
 * modeled on coding-dependency-cruiser with zero npm dependencies:
 *
 *   entry    (src/main.cpp, src/ui_bootstrap.*)
 *     -> facade   (src/backend.*)
 *     -> adapters (src/adapters/*, src/hyprpreview.*)
 *     -> protocol (src/protocol/*, src/inputmodel.*)
 *     -> core     (src/theme.*, src/tstranslator.*)
 *
 * Also checks:
 *   - zero circular #include dependencies across src/
 *   - zero unresolvable local #include "..." directives
 *   - no hardcoded libTAS install paths, pinned commit SHAs, or HKTAS game-specific
 *     strings inside src/protocol/ or src/backend.*
 *   - reports legacy QML coupling (raw state.status numeric checks, direct tools.*
 *     IPC calls) as advisory debt when --report-debt is passed
 */

import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

type LayerName = "core" | "protocol" | "adapters" | "facade" | "entry";

interface Violation {
  rule: string;
  severity: "error" | "warn";
  file: string;
  target?: string;
  line?: number;
  message: string;
}

const LAYER_RANK: Record<LayerName, number> = {
  core: 0,
  protocol: 1,
  adapters: 2,
  facade: 3,
  entry: 4,
};

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SRC_ROOT = path.join(REPO_ROOT, "src");

function walk(dir: string, exts: Set<string>): string[] {
  const results: string[] = [];
  for (const entry of readdirSync(dir)) {
    const full = path.join(dir, entry);
    const st = statSync(full);
    if (st.isDirectory()) {
      results.push(...walk(full, exts));
    } else if (exts.has(path.extname(entry))) {
      results.push(full);
    }
  }
  return results.sort();
}

function rel(file: string): string {
  return path.relative(REPO_ROOT, file).replaceAll(path.sep, "/");
}

function classifyCppLayer(relPath: string): LayerName | null {
  if (relPath === "src/main.cpp" || /^src\/ui_bootstrap\.(h|cpp)$/.test(relPath)) {
    return "entry";
  }
  if (/^src\/backend\.(h|cpp)$/.test(relPath)) {
    return "facade";
  }
  if (relPath.startsWith("src/adapters/") || /^src\/hyprpreview\.(h|cpp)$/.test(relPath)) {
    return "adapters";
  }
  if (relPath.startsWith("src/protocol/") || /^src\/inputmodel\.(h|cpp)$/.test(relPath)) {
    return "protocol";
  }
  if (/^src\/(theme|tstranslator)\.(h|cpp)$/.test(relPath)) {
    return "core";
  }
  return null;
}

function parseLocalIncludes(file: string): Array<{ raw: string; resolved: string | null; line: number }> {
  const lines = readFileSync(file, "utf8").split(/\r?\n/);
  const includes: Array<{ raw: string; resolved: string | null; line: number }> = [];
  const re = /^\s*#\s*include\s+"([^"]+)"/;

  for (let i = 0; i < lines.length; i++) {
    const match = re.exec(lines[i]);
    if (!match) continue;
    const raw = match[1];
    const fromDir = path.resolve(path.dirname(file), raw);
    const fromSrc = path.resolve(SRC_ROOT, raw);
    const resolved = existsSync(fromDir) ? fromDir : existsSync(fromSrc) ? fromSrc : null;
    includes.push({ raw, resolved, line: i + 1 });
  }
  return includes;
}

function findCycles(graph: Map<string, string[]>): string[][] {
  const cycles: string[][] = [];
  const seen = new Set<string>();
  const visiting = new Set<string>();
  const visited = new Set<string>();
  const stack: string[] = [];

  function dfs(node: string): void {
    visiting.add(node);
    stack.push(node);

    for (const next of graph.get(node) ?? []) {
      if (visiting.has(next)) {
        const idx = stack.indexOf(next);
        const cycle = stack.slice(idx).concat(next);
        const key = cycle.join(" -> ");
        if (!seen.has(key)) {
          seen.add(key);
          cycles.push(cycle);
        }
      } else if (!visited.has(next)) {
        dfs(next);
      }
    }

    stack.pop();
    visiting.delete(node);
    visited.add(node);
  }

  for (const node of [...graph.keys()].sort()) {
    if (!visited.has(node)) dfs(node);
  }
  return cycles;
}

function scanPattern(
  file: string,
  pattern: RegExp,
  rule: string,
  severity: "error" | "warn",
  message: string,
): Violation[] {
  const violations: Violation[] = [];
  const lines = readFileSync(file, "utf8").split(/\r?\n/);
  const r = rel(file);
  for (let i = 0; i < lines.length; i++) {
    if (pattern.test(lines[i])) {
      violations.push({ rule, severity, file: r, line: i + 1, message });
    }
  }
  return violations;
}

function main(): number {
  const args = new Set(process.argv.slice(2));
  const jsonOutput = args.has("--json");
  const reportDebt = args.has("--report-debt");

  const cppFiles = walk(SRC_ROOT, new Set([".h", ".hpp", ".cpp"]));
  const qmlFiles = walk(SRC_ROOT, new Set([".qml"]));

  const violations: Violation[] = [];
  const graph = new Map<string, string[]>();

  for (const file of cppFiles) {
    const fromRel = rel(file);
    const fromLayer = classifyCppLayer(fromRel);
    if (!fromLayer) {
      violations.push({
        rule: "unclassified-source",
        severity: "error",
        file: fromRel,
        message: "Source file is not assigned to an architecture layer in scripts/arch-check.ts.",
      });
    }

    const edges: string[] = [];
    for (const inc of parseLocalIncludes(file)) {
      if (!inc.resolved) {
        violations.push({
          rule: "not-to-unresolvable",
          severity: "error",
          file: fromRel,
          target: inc.raw,
          line: inc.line,
          message: `Unresolvable local include "${inc.raw}".`,
        });
        continue;
      }

      const toRel = rel(inc.resolved);
      edges.push(toRel);

      const toLayer = classifyCppLayer(toRel);
      if (fromLayer && toLayer && LAYER_RANK[toLayer] > LAYER_RANK[fromLayer]) {
        violations.push({
          rule: "no-upward-layer-dependency",
          severity: "error",
          file: fromRel,
          target: toRel,
          line: inc.line,
          message: `Upward layer dependency: ${fromLayer} -> ${toLayer} (${fromRel} -> ${toRel}).`,
        });
      }

      // Header-to-source separation: core and protocol must stay independent of Qt widget/IPC adapters.
      if (fromLayer === "protocol" && /^src\/(adapters|hyprpreview)/.test(toRel)) {
        violations.push({
          rule: "protocol-no-adapters",
          severity: "error",
          file: fromRel,
          target: toRel,
          line: inc.line,
          message: "Protocol layer must not depend on concrete adapters.",
        });
      }
    }
    graph.set(fromRel, edges);

    // Decoupling guardrails for core/protocol/facade.
    violations.push(
      ...scanPattern(
        file,
        /8eef3f194c6092fc4cc7f269aed9455e82fd148b/,
        "no-pinned-libtas-sha-in-src",
        "error",
        "Pinned libTAS commit SHA must not appear inside src/.",
      ),
    );

    if (fromRel.startsWith("src/protocol/") || /^src\/backend\.(h|cpp)$/.test(fromRel)) {
      violations.push(
        ...scanPattern(
          file,
          /\/opt\/libtas|\.local\/share\/libtas|\/libtas\/usr\/bin\/libTAS|\/libtas\/compat/,
          "no-hardcoded-libtas-paths-outside-locator",
          "error",
          "Hardcoded libTAS filesystem paths belong in src/adapters/libtas_locator.cpp.",
        ),
      );
      violations.push(
        ...scanPattern(
          file,
          /hollow_knight_Data|HKTASv1\.dll|hktas-tasinfo\.lua|\[HKTAS:|HKTAS_OUTPUT|LP_NUM_THREADS/,
          "no-game-specific-logic-in-core",
          "error",
          "Game-specific HKTAS logic belongs in src/adapters/hktas_observer.*.",
        ),
      );
    }

    if (/^src\/backend\.(h|cpp)$/.test(fromRel)) {
      violations.push(
        ...scanPattern(
          file,
          /\bstatus\s*(?:==|!=)\s*[0-3]\b/,
          "no-raw-status-enum-in-backend",
          "error",
          "Use TasUI::Protocol::SessionStatus instead of raw integer status literals.",
        ),
      );
    }
  }

  for (const cycle of findCycles(graph)) {
    violations.push({
      rule: "no-circular",
      severity: "error",
      file: cycle[0],
      message: `Circular #include dependency: ${cycle.join(" -> ")}.`,
    });
  }

  // QML coupling rules (promoted to blocking errors after debt burn-down).
  for (const file of qmlFiles) {
    violations.push(
      ...scanPattern(
        file,
        /\.status\s*(?:===|!==|==|!=)\s*[0-3]\b|\.recording\s*(?:===|!==|==|!=)\s*[0-2]\b/,
        "qml-raw-backend-enum",
        "error",
        "QML must use canonical statusName/recordingName instead of raw libTAS numeric enums.",
      ),
    );
    violations.push(
      ...scanPattern(
        file,
        /backend\.toolRequest\s*\(/,
        "qml-raw-tool-rpc",
        "error",
        "QML must call Backend.invokeTool(domain, action, args, callback) instead of raw tools.* IPC strings.",
      ),
    );
  }
  const debt: Violation[] = [];

  const errors = violations.filter((v) => v.severity === "error");

  if (jsonOutput) {
    console.log(
      JSON.stringify(
        {
          ok: errors.length === 0,
          checkedCppFiles: cppFiles.length,
          checkedQmlFiles: qmlFiles.length,
          errors,
          debt: reportDebt ? debt : undefined,
        },
        null,
        2,
      ),
    );
    return errors.length === 0 ? 0 : 1;
  }

  if (errors.length === 0) {
    console.log(
      `arch-check: PASS (${cppFiles.length} C++ files, ${qmlFiles.length} QML files, 0 boundary/cycle violations)`,
    );
  } else {
    console.error(`arch-check: FAIL (${errors.length} error(s))`);
    for (const err of errors) {
      const loc = err.line ? `${err.file}:${err.line}` : err.file;
      console.error(`  [${err.rule}] ${loc}: ${err.message}`);
    }
  }

  if (reportDebt && debt.length > 0) {
    const byRule = new Map<string, number>();
    for (const item of debt) {
      byRule.set(item.rule, (byRule.get(item.rule) ?? 0) + 1);
    }
    console.log(`legacy debt backlog (${debt.length} advisory item(s)):`);
    for (const [rule, count] of [...byRule.entries()].sort()) {
      console.log(`  - ${rule}: ${count}`);
    }
  }

  return errors.length === 0 ? 0 : 1;
}

process.exit(main());
