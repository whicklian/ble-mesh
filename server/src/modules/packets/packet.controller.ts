import type { NextFunction, Request, Response } from 'express';
import { z } from 'zod';
import { PacketService } from './packet.service.js';

const WireFrameBodySchema = z
  .object({
    wireBase64: z.string().min(4).max(1024).optional(),
    wireHex: z.string().min(8).max(1024).optional(),
  })
  .refine((d) => Boolean(d.wireBase64 || d.wireHex), {
    message: 'Either wireBase64 or wireHex is required',
  });

const PullQuerySchema = z.object({
  hint: z
    .string()
    .regex(/^[0-9a-fA-F]{8}$/)
    .optional(),
  limit: z.coerce.number().int().min(1).max(64).default(32),
});

export class PacketController {
  private readonly service: PacketService;

  constructor(service: PacketService) {
    this.service = service;
  }

  validate = (req: Request, res: Response, next: NextFunction): void => {
    try {
      const body = WireFrameBodySchema.parse(req.body);
      const result = this.service.validateWireFrame(body);
      res.status(200).json(result);
    } catch (err) {
      next(err);
    }
  };

  enqueueRelay = (req: Request, res: Response, next: NextFunction): void => {
    try {
      const body = WireFrameBodySchema.parse(req.body);
      const result = this.service.enqueueEncryptedBridge(body);
      res.status(result.duplicate ? 200 : 202).json(result);
    } catch (err) {
      next(err);
    }
  };

  pullRelay = (req: Request, res: Response, next: NextFunction): void => {
    try {
      const query = PullQuerySchema.parse(req.query);
      const frames = this.service.pullEncryptedBridge(query.hint, query.limit);
      res.status(200).json({ count: frames.length, frames });
    } catch (err) {
      next(err);
    }
  };
}
