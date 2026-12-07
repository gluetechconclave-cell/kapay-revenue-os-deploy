import { describe, expect, it } from 'vitest';
import { demoCategories, demoRecordCount } from './demoData';

describe('isolated demo data', () => {
  it('provides five deterministic synthetic records in every category', () => {
    expect(demoCategories.length).toBeGreaterThanOrEqual(10);
    for (const category of demoCategories) {
      expect(category.records).toHaveLength(5);
      expect(new Set(category.records.map((record) => record.id)).size).toBe(5);
      expect(category.records.every((record) => record.id.startsWith('DEMO-'))).toBe(true);
    }
    expect(demoRecordCount).toBe(85);
  });
});
