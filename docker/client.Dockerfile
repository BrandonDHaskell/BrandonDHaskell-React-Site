# Build-only container: produces static assets, no running service
FROM node:26-slim

WORKDIR /app

# Install from the lockfile first so this layer caches across source edits
COPY package.json package-lock.json ./
RUN npm ci

COPY . .

# Build the production bundle into /app/build
RUN npm run build
