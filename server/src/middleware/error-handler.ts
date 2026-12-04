import type { NextFunction, Request, Response } from 'express';
import { ZodError } from 'zod';
import { StructuredLogger } from '../infra/logger.js';
import { AppError } from '../shared/errors.js';

export function createErrorHandler(logger: StructuredLogger) {
  return function errorHandler(
    err: unknown,
    _req: Request,
    res: Response,
    _next: NextFunction,
  ): void {
    if (err instanceof AppError) {
      res.status(err.statusCode).json({
        error: {
          code: err.code,
          message: err.message,
          details: err.details,
        },
      });
      return;
    }

    if (err instanceof ZodError) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_ERROR',
          message: 'Request schema validation failed',
          details: err.issues,
        },
      });
      return;
    }

    const message = err instanceof Error ? err.message : 'Internal server error';
    logger.error('unhandled_error', { message });
    res.status(500).json({
      error: {
        code: 'INTERNAL_ERROR',
        message: 'Internal server error',
      },
    });
  };
}
