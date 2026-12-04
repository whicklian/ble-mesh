export interface LatencyMetricsSnapshot {
  requestsTotal: number;
  sampleCount: number;
  p50Ms: number;
  p95Ms: number;
  p99Ms: number;
}

export class LatencyTracker {
  private readonly samples: number[] = [];
  private readonly maxSamples: number;
  private totalCount = 0;

  constructor(maxSamples = 1000) {
    this.maxSamples = maxSamples;
  }

  record(durationMs: number): void {
    this.totalCount++;
    if (this.samples.length >= this.maxSamples) {
      this.samples.shift();
    }
    this.samples.push(durationMs);
  }

  snapshot(): LatencyMetricsSnapshot {
    if (this.samples.length === 0) {
      return {
        requestsTotal: this.totalCount,
        sampleCount: 0,
        p50Ms: 0,
        p95Ms: 0,
        p99Ms: 0,
      };
    }
    const sorted = [...this.samples].sort((a, b) => a - b);
    return {
      requestsTotal: this.totalCount,
      sampleCount: sorted.length,
      p50Ms: percentile(sorted, 50),
      p95Ms: percentile(sorted, 95),
      p99Ms: percentile(sorted, 99),
    };
  }
}

export function percentile(sortedValues: number[], p: number): number {
  if (sortedValues.length === 0) return 0;
  const idx = Math.min(
    sortedValues.length - 1,
    Math.max(0, Math.ceil((p / 100) * sortedValues.length) - 1),
  );
  return Number(sortedValues[idx].toFixed(3));
}
