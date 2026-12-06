import { defineConfig, devices } from '@playwright/test'

export default defineConfig({
  testDir:'./e2e',timeout:45_000,expect:{timeout:10_000},fullyParallel:false,retries:1,
  reporter:[['list'],['html',{open:'never',outputFolder:'playwright-report'}]],
  use:{baseURL:process.env.E2E_BASE_URL??'http://127.0.0.1:4173',trace:'retain-on-failure',screenshot:'only-on-failure',video:'retain-on-failure'},
  webServer:process.env.E2E_BASE_URL?undefined:{command:'npx vite --host 127.0.0.1 --port 4173',url:'http://127.0.0.1:4173',reuseExistingServer:true,timeout:120_000},
  projects:[{name:'chromium',use:{...devices['Desktop Chrome']}}],
})
