import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],

  server: {
    host: "0.0.0.0",
    port: 5173,
    // Allows your custom domain, subdomains, or any incoming host
    allowedHosts: ["app.92sol.com", ".92sol.com"],

    // The dev server proxies /api to the backend so the browser only ever
    // talks to one origin. This makes development behave like production,
    // where nginx does the same job: no CORS handling in the app itself, and
    // no API hostname compiled into the bundle.
    proxy: {
      "/api": {
        target: process.env.VITE_API_TARGET || "http://backend-service:8000",
        changeOrigin: true,
      },
      "/healthz": {
        target: process.env.VITE_API_TARGET || "http://backend-service:8000",
        changeOrigin: true,
      },
    },
  },

  build: {
    outDir: "dist",
    manifest: true,
    sourcemap: false,
  },
});