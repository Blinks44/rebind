import { defineConfig } from 'cf/config'

export default defineConfig({
  worker: {
    name: 'rebind-website',
    compatibilityDate: '2026-10-19',
    compatibilityFlags: ['nodejs_compat'],
    entrypoint: 'src/server.ts',
    workersDev: false,
    previewUrls: false,
    domains: ['rebind.moduix.dev'],
  },
})
