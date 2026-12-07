import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';
export default defineConfig({plugins:[react()],test:{environment:'jsdom',setupFiles:['./src/test/setup.ts'],globals:true,css:true,include:['src/**/*.test.{ts,tsx}']},build:{sourcemap:false,outDir:'dist',emptyOutDir:true},server:{host:'127.0.0.1'}});