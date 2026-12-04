import { Router } from 'express';
import type { DirectoryController } from './directory.controller.js';

export function createDirectoryRouter(controller: DirectoryController): Router {
  const router = Router();
  router.get('/stats', controller.stats);
  router.post('/', controller.register);
  router.get('/:hint', controller.resolve);
  return router;
}
