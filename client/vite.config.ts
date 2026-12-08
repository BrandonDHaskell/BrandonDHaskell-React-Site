import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    // Reachable from other machines on the LAN, matching the old dev-server setup
    host: true,
    port: 3000,
    strictPort: true,
  },
  build: {
    // Makefile, docker-compose and deploy.sh all expect client/build
    outDir: "build",
    emptyOutDir: true,
  },
  test: {
    environment: "jsdom",
    setupFiles: ["./src/test/setup.ts"],
    restoreMocks: true,
  },
});
