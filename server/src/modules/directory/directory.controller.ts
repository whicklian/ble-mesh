import type { NextFunction, Request, Response } from 'express';
import { HintParamSchema, RegisterDirectorySchema } from './directory.schema.js';
import { DirectoryService } from './directory.service.js';

export class DirectoryController {
  private readonly service: DirectoryService;

  constructor(service: DirectoryService) {
    this.service = service;
  }

  register = async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const parsed = RegisterDirectorySchema.parse(req.body);
      const entry = await this.service.register(parsed);
      res.status(201).json(entry);
    } catch (err) {
      next(err);
    }
  };

  resolve = async (req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const hint = HintParamSchema.parse(req.params.hint);
      const entry = await this.service.resolve(hint);
      res.status(200).json(entry);
    } catch (err) {
      next(err);
    }
  };

  stats = async (_req: Request, res: Response, next: NextFunction): Promise<void> => {
    try {
      const stats = await this.service.stats();
      res.status(200).json(stats);
    } catch (err) {
      next(err);
    }
  };
}
