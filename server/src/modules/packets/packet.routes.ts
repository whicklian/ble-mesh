import { Router } from 'express';
import type { PacketController } from './packet.controller.js';

export function createPacketRouter(controller: PacketController): Router {
  const router = Router();
  router.post('/validate', controller.validate);
  router.post('/relay', controller.enqueueRelay);
  router.get('/relay', controller.pullRelay);
  return router;
}
