FROM node:24-alpine AS builder
WORKDIR /app

COPY server/package.json server/package-lock.json* ./server/
RUN cd server && npm ci || npm install

COPY packages/protocol ./packages/protocol
COPY server ./server
RUN cd server && npm run build

FROM node:24-alpine AS runtime
WORKDIR /app/server
ENV NODE_ENV=production

COPY --from=builder /app/server/package.json ./
COPY --from=builder /app/server/node_modules ./node_modules
COPY --from=builder /app/server/dist ./dist
COPY --from=builder /app/server/src/infra/db/migrations ./dist/infra/db/migrations

EXPOSE 3000
CMD ["node", "dist/index.js"]
