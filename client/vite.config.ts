import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
    plugins: [react()],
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
});
