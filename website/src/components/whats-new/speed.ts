/// Benchmark data for the What's new page. `src/data/whats-new-benchmark.csv`
/// holds raw replicates from segul2-ms; regenerate it with
/// `python3 scripts/docs/export_whats_new.py <path-to-segul2-ms>`.
import raw from "../../data/whats-new-benchmark.csv?raw";
import { parseCsv, summarize, type Bar } from "../cli-gui/bench";

const rows = parseCsv(raw);

/// One panel per task, with a bar for each app in file order.
export function speedPanels(
  chart: "versions" | "tools",
  metric: "time_secs" | "ram_mb",
): { title: string; bars: Bar[] }[] {
  const chosen = rows.filter((row) => row.chart === chart);
  return unique(chosen.map((row) => row.panel)).map((title) => {
    const panel = chosen.filter((row) => row.panel === title);
    return {
      title,
      bars: unique(panel.map((row) => row.app)).map((app) => ({
        label: app,
        series: app === "SEGUL" || app === "SEGUL v1.0.0" ? "cli" : "other",
        ...summarize(panel.filter((row) => row.app === app).map((row) => Number(row[metric]))),
      })),
    };
  });
}

/// How many times faster SEGUL v1.0.0 is than v0.20.0 in each task.
export const speedups = speedPanels("versions", "time_secs").map(({ title, bars }) => ({
  title,
  times: bars[1].mean / bars[0].mean,
}));

function unique(values: string[]): string[] {
  return [...new Set(values)];
}
