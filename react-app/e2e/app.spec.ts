import { expect, test } from '@playwright/test';

test('React preview exposes Supabase authentication before protected workspaces', async ({ page }) => {
  await page.goto('/');

  await expect(page.getByRole('heading', { name: 'Вход в систему' })).toBeVisible();
  await expect(page.getByLabel('Электронная почта')).toBeVisible();
  await expect(page.getByLabel('Пароль')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Войти' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Обзор' })).toHaveCount(0);
});
