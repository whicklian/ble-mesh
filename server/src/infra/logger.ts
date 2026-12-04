export type LogLevel = 'debug' | 'info' | 'warn' | 'error';

const LEVEL_WEIGHT: Record<LogLevel, number> = {
  debug: 10,
  info: 20,
  warn: 30,
  error: 40,
};

const REDACTED_KEYS = new Set([
  'payload',
  'plaintext',
  'body',
  'message',
  'rawbase64',
  'rawhex',
  'wirehex',
  'wirebase64',
  'ciphertext',
]);

export interface LogRecord {
  ts: string;
  level: LogLevel;
  msg: string;
  meta?: Record<string, unknown>;
}

export type LogSink = (record: LogRecord) => void;

function sanitizeMeta(meta?: Record<string, unknown>): Record<string, unknown> | undefined {
  if (!meta) return undefined;
  const clean: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(meta)) {
    if (REDACTED_KEYS.has(key.toLowerCase())) {
      clean[key] = '[REDACTED]';
    } else if (value instanceof Uint8Array) {
      clean[key] = `[Uint8Array(${value.length})]`;
    } else if (typeof value === 'object' && value !== null && !Array.isArray(value)) {
      clean[key] = sanitizeMeta(value as Record<string, unknown>);
    } else {
      clean[key] = value;
    }
  }
  return clean;
}

export class StructuredLogger {
  private readonly minLevel: LogLevel;
  private readonly sink: LogSink;

  constructor(minLevel: LogLevel = 'info', sink?: LogSink) {
    this.minLevel = minLevel;
    this.sink =
      sink ??
      ((record) => {
        if (process.env.NODE_ENV !== 'test') {
          process.stdout.write(`${JSON.stringify(record)}\n`);
        }
      });
  }

  log(level: LogLevel, msg: string, meta?: Record<string, unknown>): void {
    if (LEVEL_WEIGHT[level] < LEVEL_WEIGHT[this.minLevel]) return;
    this.sink({
      ts: new Date().toISOString(),
      level,
      msg,
      meta: sanitizeMeta(meta),
    });
  }

  debug(msg: string, meta?: Record<string, unknown>): void {
    this.log('debug', msg, meta);
  }

  info(msg: string, meta?: Record<string, unknown>): void {
    this.log('info', msg, meta);
  }

  warn(msg: string, meta?: Record<string, unknown>): void {
    this.log('warn', msg, meta);
  }

  error(msg: string, meta?: Record<string, unknown>): void {
    this.log('error', msg, meta);
  }
}
